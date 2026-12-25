/// The cells of FONT16.TIM: Gfx_StringDraw and Gfx_MapMsg_WidthsCompute in text_draw.c.
enum GlyphMetrics {
    static let columns = 21, width = 12, height = 16
    static let space = 6
    /// The width table starts at the apostrophe.
    private static let firstCode = 39

    /// FONT_12X16_GLYPH_WIDTHS of the PAL release.
    private static let advances = [
        3, 7, 7, 11, 11, 4, 10, 4, 6, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10, 4, 4,
        10, 11, 10, 8, 13, 12, 12, 12, 13, 11, 11, 13, 12, 9, 9, 12, 12, 13, 12, 13, 11,
        13, 12, 10, 11, 13, 12, 12, 12, 11, 12, 6, 4, 6, 8, 0, 3, 9, 10, 9, 9, 9,
        7, 11, 11, 6, 6, 10, 6, 13, 11, 10, 11, 10, 8, 8, 7, 10, 10, 12, 10, 10, 9,
    ]
    /// The sign before a number. It has a code of its own beyond the letters.
    static let times = 108

    /// The cell of a character. Nil for one without a picture.
    static func cell(of byte: UInt8) -> Int? {
        // The exclamation mark and ampersand occupy the backslash and caret cells.
        let code = byte == 33 ? 92 : byte == 38 ? 94 : Int(byte), cell = code - firstCode
        return advances.indices.contains(cell) ? cell : nil
    }

    static func advance(of cell: Int) -> Int { advances[cell] }
}
