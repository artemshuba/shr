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
        11, 9, 9, 9, 9, 9, 0, 0, 9, 9, 9, 9, 9, 6, 6, 6, 6, 0, 11, 10, 10,
        10, 10, 10, 11, 0, 10, 10, 10, 10, 0, 8, 7, 12, 12, 0, 0, 0, 0, 0, 0, 0,
    ]
    /// The accents that stand over a capital letter, and how much higher than the letter they do.
    private static let diaeresis = 114, acute = 119, accentRise = 3
    /// The sign before a number. It has a code of its own beyond the letters.
    static let times = 108

    /// The cell of a character without its accent. Nil for one without a picture.
    static func cell(of byte: UInt8) -> Int? {
        let cell =
            switch byte {
            // The exclamation mark and ampersand occupy the backslash and caret cells.
            case UInt8(ascii: "!"): 92 - firstCode
            case UInt8(ascii: "&"): 94 - firstCode
            // The dash is the hyphen.
            case 0x96: 45 - firstCode
            // The ligature of "oe", the turned marks and the capital with a cedilla.
            case 0x9c: 118
            case 0xa1: 116
            case 0xbf: 115
            case 0xc7: 117
            // A, E, O and U under an accent. The original puts any other accent on an asterisk.
            case 0xc1, 0xc4: 26
            case 0xc9: 30
            case 0xd6: 40
            case 0xdc: 46
            case 0xc0...0xde: 3
            case 0xdf...: Int(byte) - 139
            default: Int(byte) - firstCode
            }
        return advances.indices.contains(cell) ? cell : nil
    }

    /// The accent that Gfx_StringDraw puts over a capital letter: its cell, and how far up it stands.
    static func accent(of byte: UInt8) -> (cell: Int, rise: Int)? {
        switch byte {
        case 0xc7: nil
        case 0xc1, 0xc9: (acute, accentRise)
        case 0xc0...0xde: (diaeresis, accentRise)
        default: nil
        }
    }

    static func advance(of cell: Int) -> Int { advances[cell] }
}
