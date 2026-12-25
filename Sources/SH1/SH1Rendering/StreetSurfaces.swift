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
    func groups(_ corners: [MapScene.Corner], batch: MapScene.Batch) -> [((any StreetSurface)?, [MapScene.Corner])] {
        let page = pages[batch.texture] ?? [:]
        return batch.groups(corners, by: Set(page.keys)).map { palette, corners in
            (palette.flatMap { page[$0] }, corners)
        }
    }
}
