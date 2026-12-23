import SH1Assets

/// The surfaces of the mods by page and palette. The first one listed for a palette wins.
struct StreetSurfaces {
    private var pages = [String: [Int: any StreetSurface]]()

    init(_ surfaces: [any StreetSurface]) {
        for surface in surfaces where pages[surface.page]?[surface.palette] == nil {
            pages[surface.page, default: [:]][surface.palette] = surface
        }
    }

    /// Keeps a triangle in one draw. The palettes without a surface share the original material.
    /// IPD packets use one palette for all vertices of a face.
    func groups(_ corners: [MapScene.Corner], batch: MapScene.Batch) -> [((any StreetSurface)?, [MapScene.Corner])] {
        guard let page = pages[batch.texture] else { return [(nil, corners)] }

        let atlas = batch.atlas
        var indices = [Int: Int]()
        var groups = [((any StreetSurface)?, [MapScene.Corner])]()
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
