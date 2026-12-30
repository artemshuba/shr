import SH1Assets

/// One palette of a texture on the disc. A map draws each material of a page with a palette of its own.
package struct TexturePalette: Hashable, Sendable {
    /// Without its folder and extension.
    package let page: String
    /// The row of the palette.
    package let index: Int

    package init(_ page: String, _ index: Int) {
        self.page = page
        self.index = index
    }
}

extension MapScene.Batch {
    /// Splits triangles by the palettes in `chosen`. The others stay together under `nil`.
    ///
    /// The groups come in the order of their first triangle, so that what draws first does not depend on `chosen`.
    /// IPD packets use one palette for all vertices of a face.
    func groups(_ corners: [MapScene.Corner], by chosen: Set<Int>) -> [(palette: Int?, corners: [MapScene.Corner])] {
        guard !chosen.isEmpty else { return [(nil, corners)] }

        var indices = [Int?: Int]()
        var groups = [(palette: Int?, corners: [MapScene.Corner])]()
        for first in stride(from: 0, to: corners.count, by: 3) {
            let uv = corners[first].uv
            let column = Int(uv.x * Float(atlas.atlasWidth)) / atlas.width
            let row = Int(uv.y * Float(atlas.atlasHeight)) / atlas.height
            let index = row * atlas.columns + column
            let palette = chosen.contains(index) ? index : nil
            let group = indices[palette] ?? groups.count
            if group == groups.count {
                indices[palette] = group
                groups.append((palette, []))
            }
            groups[group].corners.append(contentsOf: corners[first..<first + 3])
        }

        return groups
    }
}
