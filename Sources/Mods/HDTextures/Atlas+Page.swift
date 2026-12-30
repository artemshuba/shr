import SH1Assets

extension Atlas {
    /// Whether a palette has no holes.
    func isOpaque(palette: Int) -> Bool {
        guard (0..<palettes).contains(palette) else { return false }

        let left = palette % columns * width, top = palette / columns * height
        return (top..<top + height).allSatisfy { row in
            (left..<left + width).allSatisfy { rgba[4 * (row * atlasWidth + $0) + 3] == .max }
        }
    }
}
