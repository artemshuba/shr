import SH1Assets

/// The letters of the original on a ``ScreenCanvas``: Gfx_StringDraw.
struct MenuFont {
    /// The middle of the picture in the numbers that the original gives to its texts.
    static let middle = SIMD2(160, 112)
    /// A space that is as wide as a digit, and one step back.
    private static let wideSpace: (code: UInt8, width: Int) = (11, 10), backspace: UInt8 = 1

    /// Half lines of a letter that is as large as on the list of saves, among those of half the height.
    private static let tallHeight = 31

    private let cells: [ScreenCanvas.Texture]

    init(_ font: Atlas) {
        let picture = ScreenCanvas.Texture(width: font.width, height: font.height, rgba: font.unpacked())
        let size = SIMD2(GlyphMetrics.width, GlyphMetrics.height)
        cells = (0..<font.height / size.y * GlyphMetrics.columns).map {
            picture[SIMD2($0 % GlyphMetrics.columns, $0 / GlyphMetrics.columns) &* size, size]
        }
    }

    /// - Parameters:
    ///   - place: As the original counts it, with ``middle`` in the middle of the picture.
    ///   - length: How many letters show.
    ///   - isTall: `enableHalfHeightGlyphs`: twice the height, at twice the distance from ``middle``.
    /// - Returns: Where the next letter would stand.
    @discardableResult
    func draw(
        _ text: String, at place: SIMD2<Int>, length: Int = .max, color: TextColor = .white, isTall: Bool = false,
        on canvas: inout ScreenCanvas
    ) -> SIMD2<Int> {
        var place = place, left = length
        let start = place.x
        for byte in text.consoleBytes where left > 0 {
            switch byte {
            case 10, 13: place = [start, place.y + GlyphMetrics.height]
            case 32, 95: place.x += GlyphMetrics.space
            case Self.wideSpace.code: place.x += Self.wideSpace.width
            case Self.backspace: place.x -= 1
            default:
                guard let cell = GlyphMetrics.cell(of: byte) else { continue }

                if let accent = GlyphMetrics.accent(of: byte) {
                    drawCell(accent.cell, at: place &- [0, accent.rise], color: color, isTall: isTall, on: &canvas)
                }
                drawCell(cell, at: place, color: color, isTall: isTall, on: &canvas)
                place.x += GlyphMetrics.advance(of: cell)
                left -= 1
            }
        }
        return place
    }

    /// How far a text of one line goes.
    func width(of text: String) -> Int {
        text.consoleBytes.reduce(0) { width, byte in
            switch byte {
            case 32, 95: width + GlyphMetrics.space
            case Self.wideSpace.code: width + Self.wideSpace.width
            case Self.backspace: width - 1
            default: width + (GlyphMetrics.cell(of: byte).map(GlyphMetrics.advance) ?? 0)
            }
        }
    }

    /// Parts a text of one line at its spaces.
    /// - Parameter room: How far a line can go. A longer word gets a line of its own.
    func lines(of text: String, room: Int) -> [String] {
        text.split(separator: " ").reduce(into: [String]()) { lines, word in
            let longer = lines.last.map { "\($0) \(word)" }
            if let longer, width(of: longer) <= room {
                lines[lines.count - 1] = longer
            } else {
                lines.append(String(word))
            }
        }
    }

    /// Gfx_StringDrawInt, which has no use for its least number of digits.
    @discardableResult
    func draw(
        _ number: Int, at place: SIMD2<Int>, color: TextColor = .white, on canvas: inout ScreenCanvas
    ) -> SIMD2<Int> {
        draw(String(number), at: place, color: color, on: &canvas)
    }

    /// The sign between a thing and how many of it there are.
    func drawTimes(at place: SIMD2<Int>, on canvas: inout ScreenCanvas) {
        drawCell(GlyphMetrics.times, at: place, color: .white, on: &canvas)
    }

    /// Its name keeps it apart from ``draw(_:at:color:on:)``, which writes a number.
    private func drawCell(
        _ cell: Int, at place: SIMD2<Int>, color: TextColor, isTall: Bool = false, on canvas: inout ScreenCanvas
    ) {
        let extent = SIMD2<Float>(Float(GlyphMetrics.width), Float(GlyphMetrics.height))
        let corner = SIMD2<Float>(place &- Self.middle)
        canvas.draw(
            cells[cell], at: isTall ? [corner.x, corner.y * 2] : corner,
            size: isTall ? [extent.x, Float(Self.tallHeight)] : extent, from: .zero, extent: extent,
            shade: color.factors)
    }
}
