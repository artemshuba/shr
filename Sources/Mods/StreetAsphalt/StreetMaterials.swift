import AtomicBase
import CoreImage
import Foundation
import OSLog
import SH1Assets
import SH1Rendering
import SHRendering

/// Resolves the TIM/CLUT pairs of the old town's streets at scene installation. Optional overrides
/// are plain data in the player's folder. Shader source always comes from the app.
struct StreetMaterials {
    private struct Mapping: Decodable {
        let page: String
        let palette: Int
        let material: String
        let upscaledRegion: SIMD4<Int>?
        let protectHighlights: SIMD2<Float>?
        let protectedDiscs: [SIMD4<Float>]?

        var valid: Bool {
            guard !material.isEmpty, !material.contains("/"), (0..<64).contains(palette) else { return false }
            if let range = protectHighlights, !(0 <= range.x && range.x < range.y && range.y <= 1) { return false }
            let discs = protectedDiscs ?? []
            return discs.count <= 2 && discs.allSatisfy { $0.z >= 0 && $0.z < $0.w }
        }
    }

    /// Opaque RGB repaint of a rectangle of 32-texel cells. Keep the original atlas for alpha.
    struct Repaint {
        let region: SIMD4<Float>
        let texture: TextureReference

        /// - Parameters:
        ///   - page: The original, whose tone the repaint takes. Without it, the sheet stays as it is.
        ///   - highlights: The green values between which the ground becomes paint.
        init?(region: SIMD4<Int>?, file: URL, page: Atlas? = nil, palette: Int = 0, highlights: SIMD2<Float>? = nil) {
            guard let region, (0...224).contains(region.x), (0...224).contains(region.y),
                (32...(256 - region.x)).contains(region.z), (32...(256 - region.y)).contains(region.w),
                [region.x, region.y, region.z, region.w].allSatisfy({ $0.isMultiple(of: 32) }),
                FileManager.default.fileExists(atPath: file.path), let image = CIImage(contentsOf: file)
            else { return nil }
            let width = Int(image.extent.width)
            let height = Int(image.extent.height)
            let scale = width / region.z
            guard (1...32).contains(scale), scale.nonzeroBitCount == 1,
                width == region.z * scale, height == region.w * scale, max(width, height) <= 4096
            else { return nil }
            self.region = SIMD4<Float>(region)
            guard let page, palette < page.palettes, let highlights else {
                texture = .file(file, colorEncoding: .linear)
                return
            }

            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false]).render(
                image, toBitmap: &pixels, rowBytes: width * 4, bounds: image.extent, format: .RGBA8, colorSpace: nil)
            let matched = RepaintTone.match(
                pixels, scale: scale, to: page, palette: palette, region: region, highlights: highlights)
            texture = .generated(TextureAsset(width: width, height: height, bytes: matched), colorEncoding: .linear)
        }
    }

    struct Binding: StreetSurface {
        enum Look: String {
            case upscaled = "Upscaled", layered = "Layered", physical = "Physical"
        }

        let name, page: String
        let palette: Int
        let surface: LayeredMaterial
        let repaint: Repaint?
        let highlights: SIMD2<Float>?
        let discs: [SIMD4<Float>]

        var presetLook: String { (surface.hasWear ? Look.layered : .upscaled).rawValue }

        func color(at position: SIMD3<Float>) -> Vector3 { StreetPatches.color(at: position) }

        @MainActor func prepare(
            _ shader: ShaderMaterial, atlas: Atlas, cullMode: MaterialCullMode
        ) -> [SurfaceLook] {
            bind(to: shader, atlas: atlas)
            var looks = [SurfaceLook(name: Look.upscaled.rawValue)]
            if surface.hasWear { looks.append(SurfaceLook(name: Look.layered.rawValue)) }
            if let material = physicalMaterial(atlas: atlas, cullMode: cullMode) {
                looks.append(SurfaceLook(name: Look.physical.rawValue, material: material))
            }
            return looks
        }

        @MainActor func show(_ look: String?, on shader: ShaderMaterial) {
            let mode: LayeredMaterial.Mode =
                switch look.flatMap(Look.init) {
                case .upscaled: .upscaled
                case .layered: .layered
                case .physical, nil: .original
                }
            LayeredMaterial.setMode(mode, on: shader)
            // Upscaled borrows the slot of the wear map for a repaint.
            guard let repaint, let wear = surface.wearTexture else { return }

            shader.textures[2] = mode == .upscaled ? repaint.texture : wear
        }

        /// The secondary UV carries RGB only. Cutout palettes need the primary UV for their alpha.
        /// The mesh supplies ``StreetPatches`` as its vertex colors.
        @MainActor private func physicalMaterial(atlas: Atlas, cullMode: MaterialCullMode) -> TextureMaterial? {
            guard palette < atlas.palettes else { return nil }
            let x = palette % atlas.columns * atlas.width
            let y = palette / atlas.columns * atlas.height
            for row in y..<(y + atlas.height) {
                let start = (row * atlas.atlasWidth + x) * 4 + 3
                for index in stride(from: start, to: start + atlas.width * 4, by: 4) {
                    if atlas.rgba[index] != 255 { return nil }
                }
            }
            let tint = StreetTint.calm(atlas, palette: palette, highlights: highlights, discs: discs)
            let material = surface.physicalMaterial(tint: .generated(tint), cullMode: cullMode)
            material?.usesVertexColor = true
            return material
        }

        @MainActor private func bind(to material: ShaderMaterial, atlas: Atlas) {
            surface.bind(to: material)
            let range = highlights ?? .zero
            material.parameters.vector9 = [Float(atlas.width), Float(atlas.height), range.x, range.y]
            material.parameters.vector10 = discs.first ?? .zero
            material.parameters.vector11 = discs.dropFirst().first ?? .zero
            if let repaint {
                material.parameters.vector14 = repaint.region
                if material.textures.count == 2 { material.textures.append(repaint.texture) }
            }
        }
    }

    private(set) var surfaces = [Binding]()
    subscript(page: String, palette: Int) -> Binding? {
        surfaces.first { $0.page == page && $0.palette == palette }
    }

    private static let log = Logger(subsystem: "Mods", category: "StreetMaterials")

    /// - Parameter pages: The original textures, for the tone of a repaint.
    init(directory: URL? = nil, pages: [MapScene.Batch] = []) {
        guard let directory else { return }
        func json(_ name: String) throws -> Data {
            let path = directory.appending(path: name + ".json")
            if FileManager.default.fileExists(atPath: path.path) { return try Data(contentsOf: path) }
            guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Materials")
            else { throw CocoaError(.fileNoSuchFile) }
            return try Data(contentsOf: url)
        }

        guard let mappings = try? JSONDecoder().decode([Mapping].self, from: json("Opening")) else {
            Self.log.warning("Could not read the material table. Using disc textures.")
            return
        }
        var loaded = [String: LayeredMaterial]()
        for row in mappings {
            guard row.valid, self[row.page, row.palette] == nil else {
                Self.log.warning("Invalid or duplicate material assignment for \(row.page) palette \(row.palette).")
                continue
            }
            do {
                let surface =
                    try loaded[row.material] ?? LayeredMaterial(json: json(row.material), directory: directory)
                loaded[row.material] = surface
                surfaces.append(
                    Binding(
                        name: row.material, page: row.page, palette: row.palette, surface: surface,
                        repaint: Repaint(
                            region: row.upscaledRegion, file: directory.appending(path: row.material + "-Upscaled.png"),
                            page: pages.first { $0.texture == row.page }?.atlas, palette: row.palette,
                            highlights: row.protectHighlights),
                        highlights: row.protectHighlights, discs: row.protectedDiscs ?? []))
            } catch {
                Self.log.warning("Skipping \(row.material). \(String(describing: error))")
            }
        }
    }
}
