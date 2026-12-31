import SH1Assets
import simd

extension Atlas {
    /// Where a texture coordinate of the atlas with all palettes lies on the page.
    func texel(_ place: SIMD2<Float>, palette: Int) -> SIMD2<Float> {
        let page = SIMD2(palette % columns * width, palette / columns * height)
        return place * SIMD2(Float(atlasWidth), Float(atlasHeight)) - SIMD2<Float>(page)
    }

    /// Whether a palette has no holes.
    func isOpaque(palette: Int) -> Bool {
        guard (0..<palettes).contains(palette) else { return false }

        let left = palette % columns * width, top = palette / columns * height
        return (top..<top + height).allSatisfy { row in
            (left..<left + width).allSatisfy { rgba[4 * (row * atlasWidth + $0) + 3] == .max }
        }
    }
}
