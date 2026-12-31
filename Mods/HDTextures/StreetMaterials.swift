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
        let texture: DeferredTexture

        /// - Parameters:
        ///   - page: The original, whose tone the repaint takes. Without it, the sheet stays as it is.
        ///   - highlights: The green values between which the ground becomes paint.
        init?(region: SIMD4<Int>?, file: URL, page: Atlas? = nil, palette: Int = 0, highlights: SIMD2<Float>? = nil) {
            guard let region, (0...224).contains(region.x), (0...224).contains(region.y),
                (32...(256 - region.x)).contains(region.z), (32...(256 - region.y)).contains(region.w),
                [region.x, region.y, region.z, region.w].allSatisfy({ $0.isMultiple(of: 32) }),
                let size = PictureHeader.size(of: file)
            else { return nil }

            let width = size.x, height = size.y
            let scale = width / region.z
            guard (1...32).contains(scale), scale.nonzeroBitCount == 1,
                width == region.z * scale, height == region.w * scale, max(width, height) <= 4096
            else { return nil }
            self.region = SIMD4<Float>(region)
            guard let page, palette < page.palettes, let highlights else {
                texture = DeferredTexture { .file(file, colorEncoding: .linear) }
                return
            }

            texture = DeferredTexture {
                CIImage(contentsOf: file).map { image in
                    let matched = RepaintTone.match(
                        LocalPicture.pixels(of: image, in: image.extent), scale: scale, to: page, palette: palette,
                        region: region, highlights: highlights)
                    let asset = TextureAsset(width: width, height: height, bytes: matched)
                    return .generated(asset, colorEncoding: .linear)
                }
            }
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
        /// See ``StreetTint``. All draws of the page share it. Nil for a palette with holes, whose alpha needs the
        /// first texture coordinates.
        let tint: DeferredTexture

        var textures: [DeferredTexture] { surface.textures + (repaint.map { [$0.texture] } ?? []) }

        /// A repaint is closer to the disc than the wear.
        var presetLook: String { (repaint == nil && surface.hasWear ? Look.layered : .upscaled).rawValue }

        func color(at position: SIMD3<Float>) -> Vector3 { StreetPatches.color(at: position) }

        @MainActor func prepare(
            _ shader: ShaderMaterial, atlas: Atlas, cullMode: MaterialCullMode
        ) -> [SurfaceLook] {
            bind(to: shader, atlas: atlas)
            var looks = [SurfaceLook(name: Look.upscaled.rawValue)]
            if surface.hasWear { looks.append(SurfaceLook(name: Look.layered.rawValue)) }
            if let material = physicalMaterial(cullMode: cullMode) {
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
            surface.show(mode, repaint: repaint?.texture, on: shader)
        }

        /// The mesh supplies ``StreetPatches`` as its vertex colors.
        @MainActor private func physicalMaterial(cullMode: MaterialCullMode) -> TextureMaterial? {
            guard surface.hasMaps, let tint = tint.reference else { return nil }

            let material = surface.physicalMaterial(tint: tint, cullMode: cullMode)
            material?.usesVertexColor = true
            return material
        }

        @MainActor private func bind(to material: ShaderMaterial, atlas: Atlas) {
            surface.bind(to: material, hasRepaint: repaint != nil)
            let range = highlights ?? .zero
            material.parameters.vector9 = [Float(atlas.width), Float(atlas.height), range.x, range.y]
            material.parameters.vector10 = discs.first ?? .zero
            material.parameters.vector11 = discs.dropFirst().first ?? .zero
            if let repaint { material.parameters.vector14 = repaint.region }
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
                let atlas = pages.first { $0.texture == row.page }?.atlas
                surfaces.append(
                    Binding(
                        name: row.material, page: row.page, palette: row.palette, surface: surface,
                        repaint: Repaint(
                            region: row.upscaledRegion, file: directory.appending(path: row.material + "-Upscaled.png"),
                            page: atlas, palette: row.palette,
                            highlights: row.protectHighlights),
                        highlights: row.protectHighlights, discs: row.protectedDiscs ?? [],
                        tint: Self.tint(for: row, of: atlas)))
            } catch {
                Self.log.warning("Skipping \(row.material). \(String(describing: error))")
            }
        }
    }

    private static func tint(for row: Mapping, of atlas: Atlas?) -> DeferredTexture {
        let palette = row.palette, highlights = row.protectHighlights, discs = row.protectedDiscs ?? []
        return DeferredTexture {
            guard let atlas, atlas.isOpaque(palette: palette) else { return nil }

            return .generated(StreetTint.calm(atlas, palette: palette, highlights: highlights, discs: discs))
        }
    }
}
