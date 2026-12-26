import SH1Assets

/// Compose a PAL message at native resolution, as far as it has been typed.
package struct SubtitleBitmap {
    /// A picture of the font in its place.
    private struct Glyph {
        let cell, x, line: Int
        /// The accent over it.
        let accent: (cell: Int, rise: Int)?
        let factors: SIMD3<Float>?
    }

    /// The lines of a page before anything is drawn.
    private struct Layout {
        var glyphs = [Glyph]()
        /// How far each line goes.
        var widths = [0]
        /// What the original takes for that when it looks for the middle: Gfx_MapMsg_WidthsCompute. A capital letter
        /// with an accent counts for nothing there.
        var measures = [0]

        /// Nil for a letter that the font does not have.
        init?(_ text: String, colors: [TextColor]) {
            for (place, byte) in text.consoleBytes.enumerated() {
                let line = widths.count - 1
                switch byte {
                case 10, 13:
                    widths.append(0)
                    measures.append(0)
                case 32, 95:
                    widths[line] += GlyphMetrics.space
                    measures[line] += GlyphMetrics.space
                default:
                    guard let cell = GlyphMetrics.cell(of: byte) else { return nil }

                    let accent = GlyphMetrics.accent(of: byte), advance = GlyphMetrics.advance(of: cell)
                    glyphs.append(
                        Glyph(
                            cell: cell, x: widths[line], line: line, accent: accent,
                            factors: colors.indices.contains(place) ? colors[place].factors : nil))
                    widths[line] += advance
                    if accent == nil { measures[line] += advance }
                }
            }
        }
    }

    package let width, height: Int
    package private(set) var rgba: [UInt8]

    /// - Parameters:
    ///   - length: How many characters show. The page keeps the place of all of them.
    ///   - colors: One for every character of the text. Empty for text that is all white.
    ///   - isCentered: Whether every line stands in the middle, or all of them start at the left.
    package init?(
        _ text: String, font: Atlas, length: Int = .max, colors: [TextColor] = [], isCentered: Bool = true
    ) {
        guard font.width == 256, font.height == 96, font.palettes == 1,
            let layout = Layout(text, colors: colors), let longest = layout.measures.max(), longest > 0
        else { return nil }

        // The middle of the picture is the middle of the page, so both sides get what one of them needs.
        let excess = zip(layout.widths, layout.measures).map { $0 - $1 }.max() ?? 0
        width = longest + 2 * excess
        // An accent in the first line stands above it. The page keeps its place from the bottom.
        let rise = layout.glyphs.lazy.prefix { $0.line == 0 }.compactMap { $0.accent?.rise }.max() ?? 0
        height = layout.widths.count * GlyphMetrics.height + rise
        rgba = [UInt8](repeating: 0, count: width * height * 4)
        for glyph in layout.glyphs.prefix(max(0, length)) {
            let indent = isCentered ? (longest - layout.measures[glyph.line]) / 2 : 0
            let place = SIMD2(excess + glyph.x + indent, rise + glyph.line * GlyphMetrics.height)
            if let accent = glyph.accent {
                draw(accent.cell, at: place &- [0, accent.rise], factors: glyph.factors, from: font)
            }
            draw(glyph.cell, at: place, factors: glyph.factors, from: font)
        }
    }

    private mutating func draw(_ cell: Int, at place: SIMD2<Int>, factors: SIMD3<Float>?, from font: Atlas) {
        let u = cell % GlyphMetrics.columns * GlyphMetrics.width
        let v = cell / GlyphMetrics.columns * GlyphMetrics.height
        for y in 0..<GlyphMetrics.height {
            for x in 0..<min(GlyphMetrics.width, width - place.x) {
                let source = ((v + y) * font.width + u + x) * 4
                guard font.rgba[source + 3] != 0 else { continue }

                let target = ((place.y + y) * width + place.x + x) * 4
                for c in 0..<4 { rgba[target + c] = font.rgba[source + c] }
                guard let factors else { continue }

                for c in 0..<3 { rgba[target + c] = UInt8(min(255, Float(font.rgba[source + c]) * factors[c])) }
            }
        }
    }
}
