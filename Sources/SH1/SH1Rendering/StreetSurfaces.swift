import SH1Assets

/// The surfaces of the mods by page and palette. The first match for each triangle wins.
struct StreetSurfaces {
    private var pages = [String: [Int: [any StreetSurface]]]()

    init(_ surfaces: [any StreetSurface]) {
        for surface in surfaces {
            pages[surface.page, default: [:]][surface.palette, default: []].append(surface)
        }
    }

    /// Keeps a triangle in one draw. The palettes without a surface share the original material.
    func groups(_ corners: [MapScene.Corner], batch: MapScene.Batch) -> [((any StreetSurface)?, [MapScene.Corner])] {
        let page = pages[batch.texture] ?? [:]
        var groups = [((any StreetSurface)?, [MapScene.Corner])]()
        for (palette, vertices) in batch.groups(corners, by: Set(page.keys)) {
            guard let palette, let options = page[palette] else {
                groups.append((nil, vertices))
                continue
            }
            var indices = [Int?: Int]()
            for start in stride(from: 0, to: vertices.count, by: 3) {
                let triangle = vertices[start..<start + 3]
                let index = options.firstIndex { $0.covers(triangle, atlas: batch.atlas) }
                if indices[index] == nil {
                    indices[index] = groups.count
                    groups.append((index.map { options[$0] }, []))
                }
                if let target = indices[index] { groups[target].1.append(contentsOf: triangle) }
            }
        }
        return groups
    }
}
