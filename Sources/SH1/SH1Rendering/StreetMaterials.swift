import AtomicBase
import Foundation
import OSLog
import SH1Assets
import SHRendering

/// Resolves the opening map's TIM/CLUT pairs at scene installation. Optional overrides
/// are plain data in the local art directory. Shader source always comes from the app.
struct StreetMaterials {
    private struct Mapping: Decodable {
        let page: String
        let palette: Int
        let material: String
        let protectHighlights: SIMD2<Float>?
        let protectedDiscs: [SIMD4<Float>]?

        var valid: Bool {
            guard !material.isEmpty, !material.contains("/"), (0..<64).contains(palette) else { return false }
            if let range = protectHighlights, !(0 <= range.x && range.x < range.y && range.y <= 1) { return false }
            let discs = protectedDiscs ?? []
            return discs.count <= 2 && discs.allSatisfy { $0.z >= 0 && $0.z < $0.w }
        }
    }

    struct Binding {
        let name: String
        let palette: Int
        let surface: LayeredMaterial
        let highlights: SIMD2<Float>?
        let discs: [SIMD4<Float>]

        /// The secondary UV carries RGB only. Cutout palettes need the primary UV for their alpha.
        /// The mesh supplies ``StreetPatches`` as its vertex colors.
        @MainActor func physicalMaterial(atlas: Atlas, cullMode: MaterialCullMode) -> TextureMaterial? {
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

        @MainActor func apply(to material: ShaderMaterial, atlas: Atlas) {
            surface.bind(to: material)
            let range = highlights ?? .zero
            material.parameters.vector9 = [Float(atlas.width), Float(atlas.height), range.x, range.y]
            material.parameters.vector10 = discs.first ?? .zero
            material.parameters.vector11 = discs.dropFirst().first ?? .zero
        }
    }

    private var pages = [String: [Int: Binding]]()
    subscript(page: String, palette: Int) -> Binding? { pages[page]?[palette] }

    private static let log = Logger(subsystem: "SH1Rendering", category: "StreetMaterials")

    init(directory: URL? = nil) {
        guard let directory else { return }
        func json(_ name: String) throws -> Data {
            let path = directory.appending(path: name + ".json")
            if FileManager.default.fileExists(atPath: path.path) { return try Data(contentsOf: path) }
            guard let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Materials")
            else { throw CocoaError(.fileNoSuchFile) }
            return try Data(contentsOf: url)
        }

        guard let mappings = try? JSONDecoder().decode([Mapping].self, from: json("Opening")) else {
            Self.log.warning("Could not read the opening material table. Using disc textures.")
            return
        }
        var loaded = [String: LayeredMaterial]()
        for row in mappings {
            guard row.valid, pages[row.page]?[row.palette] == nil else {
                Self.log.warning("Invalid or duplicate material assignment for \(row.page) palette \(row.palette).")
                continue
            }
            do {
                let surface =
                    try loaded[row.material] ?? LayeredMaterial(json: json(row.material), directory: directory)
                loaded[row.material] = surface
                pages[row.page, default: [:]][row.palette] = Binding(
                    name: row.material, palette: row.palette, surface: surface, highlights: row.protectHighlights,
                    discs: row.protectedDiscs ?? [])
            } catch {
                Self.log.warning("Skipping \(row.material). \(String(describing: error))")
            }
        }
    }

    /// Keep a triangle in one draw. Unassigned palettes share the original material.
    /// IPD packets use one palette for all vertices of a face.
    func groups(_ corners: [MapScene.Corner], batch: MapScene.Batch) -> [(Binding?, [MapScene.Corner])] {
        guard let page = pages[batch.texture] else { return [(nil, corners)] }
        let atlas = batch.atlas
        var indices = [Int: Int]()
        var groups = [(Binding?, [MapScene.Corner])]()
        for first in stride(from: 0, to: corners.count, by: 3) {
            let uv = corners[first].uv
            let column = Int(uv.x * Float(atlas.atlasWidth)) / atlas.width
            let row = Int(uv.y * Float(atlas.atlasHeight)) / atlas.height
            let palette = row * atlas.columns + column
            let key = page[palette] == nil ? -1 : palette
            let index = indices[key] ?? groups.count
            if index == groups.count {
                indices[key] = index
                groups.append((page[palette], []))
            }
            groups[index].1.append(contentsOf: corners[first..<first + 3])
        }
        return groups
    }
}
