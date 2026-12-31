import AtomicBase
import SH1Assets
import SH1Rendering
import SHRendering

/// A part of a palette with a sheet of its own: the slabs of the sidewalk or the side of a curb.
struct TileSurface: StreetSurface {
    enum Shape {
        case paving(PavingGrid, DeferredTexture)
        /// The wear is nil without its sheets, and there is no ``HDLook/layered`` then.
        case strip(TileStrip, DeferredTexture, wear: DeferredTexture?)
    }

    let name, page: String
    let palette: Int
    let shape: Shape

    var presetLook: String { HDLook.upscaled.rawValue }

    var textures: [DeferredTexture] {
        switch shape {
        case .paving(_, let sheet): [sheet]
        case .strip(_, let strip, let wear): [strip] + (wear.map { [$0] } ?? [])
        }
    }

    func color(at position: SIMD3<Float>) -> Vector3 { Vector3(1, 1, 1) }

    func covers(_ triangle: ArraySlice<MapScene.Corner>, atlas: Atlas) -> Bool {
        let texels = bounds(of: triangle, atlas: atlas)
        // A face beside the tile can use its last row as a plain color.
        guard texels.x < texels.z, texels.y < texels.w else { return false }

        return switch shape {
        case .strip(let tile, _, _):
            texels.x >= tile.bounds.x && texels.z <= tile.bounds.z
                && texels.y >= tile.bounds.y && texels.w <= tile.bounds.w
        case .paving(let paving, _):
            paving.cell(at: texels) != nil && paving.covers(triangle)
        }
    }

    /// The slabs of a palette stay in one draw, in the order of the disc. The whole part of a coordinate is the cell of
    /// the sheet.
    func coordinates(_ corners: [MapScene.Corner], atlas: Atlas) -> [SIMD2<Float>]? {
        guard case .paving(let paving, _) = shape else { return nil }

        var places = [SIMD2<Float>]()
        places.reserveCapacity(corners.count)
        for first in stride(from: 0, to: corners.count, by: 3) {
            let triangle = corners[first..<first + 3]
            guard let cell = paving.cell(at: bounds(of: triangle, atlas: atlas)) else { return nil }

            places += triangle.map { paving.place(of: atlas.texel($0.uv, palette: palette), in: cell) }
        }
        return places
    }

    @MainActor func prepare(
        _ material: ShaderMaterial, atlas: Atlas, cullMode: MaterialCullMode
    ) -> [SurfaceLook] {
        HDLook.reserveSlots(of: material)
        var looks = [HDLook.upscaled]
        switch shape {
        case .paving(let paving, _):
            let panels = paving.panels ?? []
            material.parameters.vector9 = [
                HDLook.Kind.paving.rawValue, Float(paving.grid.x), Float(paving.grid.y), 0,
            ]
            material.parameters.vector10 = panels.first ?? .zero
            material.parameters.vector11 = panels.dropFirst().first ?? .zero
            looks.append(.layered)
        case .strip(let tile, _, let wear):
            material.parameters.vector9 = [HDLook.Kind.tile.rawValue, 0, 0, 0]
            material.parameters.vector5 = tile.transform(palette: palette, atlas: atlas)
            if wear != nil, let scatter = tile.scatter {
                material.parameters.vector6 = [
                    tile.displacementScale ?? 0, scatter.spacingMeters, scatter.chipChance, scatter.runoffChance,
                ]
                material.parameters.vector7 = scatter.chipCenters
                material.parameters.vector8 = scatter.runoffCenters
                looks.append(.layered)
            }
        }
        return looks.map { SurfaceLook(name: $0.rawValue) }
    }

    @MainActor func show(_ look: String?, on shader: ShaderMaterial) {
        HDLook.show(look.flatMap(HDLook.init), textures, on: shader)
    }

    /// The least and the greatest texel of a triangle on the page.
    private func bounds(of triangle: ArraySlice<MapScene.Corner>, atlas: Atlas) -> SIMD4<Int> {
        let page = SIMD2(palette % atlas.columns * atlas.width, palette / atlas.columns * atlas.height)
        let size = SIMD2(Float(atlas.atlasWidth), Float(atlas.atlasHeight))
        let texels = triangle.map { SIMD2<Int>($0.uv * size, rounding: .towardZero) &- page }
        let xs = texels.map(\.x), ys = texels.map(\.y)
        return [xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0]
    }
}
