import SH1Assets

/// Compose a PAL message at native resolution, as far as it has been typed.
package struct SubtitleBitmap {
    package let width, height: Int
    package let rgba: [UInt8]

    /// - Parameters:
    ///   - length: How many characters show. The page keeps the place of all of them.
    ///   - colors: One for every character of the text. Empty for text that is all white.
    ///   - isCentered: Whether every line stands in the middle, or all of them start at the left.
    package init?(
        _ text: String, font: Atlas, length: Int = .max, colors: [TextColor] = [], isCentered: Bool = true
    ) {
        guard font.width == 256, font.height == 96, font.palettes == 1 else { return nil }
        var glyphs = [(index: Int, x: Int, line: Int, factors: SIMD3<Float>?)]()
        var widths = [0]
        for (place, byte) in text.utf8.enumerated() {
            let line = widths.count - 1
            switch byte {
            case 10: widths.append(0)
            case 32, 95: widths[line] += GlyphMetrics.space
            default:
                guard let index = GlyphMetrics.cell(of: byte) else { return nil }

                glyphs.append(
                    (index, widths[line], line, colors.indices.contains(place) ? colors[place].factors : nil))
                widths[line] += GlyphMetrics.advance(of: index)
            }
        }
        guard let longest = widths.max(), longest > 0 else { return nil }
        width = longest
        height = widths.count * 16
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for glyph in glyphs.prefix(max(0, length)) {
            let u = (glyph.index % GlyphMetrics.columns) * 12, v = (glyph.index / GlyphMetrics.columns) * 16
            let left = glyph.x + (isCentered ? (width - widths[glyph.line]) / 2 : 0)
            for y in 0..<16 {
                for x in 0..<min(12, width - left) {
                    let src = ((v + y) * font.width + u + x) * 4
                    guard font.rgba[src + 3] != 0 else { continue }
                    let dst = ((glyph.line * 16 + y) * width + left + x) * 4
                    for c in 0..<4 { pixels[dst + c] = font.rgba[src + c] }
                    guard let factors = glyph.factors else { continue }

                    for c in 0..<3 { pixels[dst + c] = UInt8(min(255, Float(font.rgba[src + c]) * factors[c])) }
                }
            }
        }
        rgba = pixels
    }
}
