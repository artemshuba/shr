import Foundation

/// What the options show.
///
/// A class, for the same reason as ``CafeTrack``.
package final class OptionAssets: Sendable {
    /// The small letters: Text_Debug_Draw.
    package enum SmallLetters {
        package static let size = 8, columns = 32
        /// The first letter of the file.
        static let first = 42
        /// The colors that func_8003652C gives to them. The others stay clear.
        fileprivate static let face = 14, shade = 15
        fileprivate static let faceColor: [UInt8] = [255, 255, 255, 255], shadeColor: [UInt8] = [65, 0, 32, 255]
        fileprivate static let fileSize = SIMD2(256, 16)

        /// The cell of a letter. Nil for a space.
        package static func cell(of byte: UInt8) -> Int? { byte > first ? Int(byte) - first : nil }
    }

    /// The pictures of the buttons, one under the other.
    private static let buttonOrigin = SIMD2(116, 0), buttonSpacing = 16, buttonCount = 16
    package static let buttonSize = 12

    package let font: Atlas
    package let background: DiscPicture
    package let letters: DiscPicture
    /// By the number of a button on the pad. The directions have none.
    package let buttons: [DiscPicture]
    package let bulletFactors: [String]
    private let words: [OptionWord: String]

    package init(_ library: Library) throws {
        font = try Atlas.subtitles(library.file("1ST/FONT16.TIM"))
        background = try library.picture("TIM/OPTION.TIM")
        letters = try Self.letters(in: library.file("1ST/FONT8NOC.TIM"))
        buttons = try (0..<Self.buttonCount).map { button in
            // The file begins with L2, the ninth.
            let row = (button + Self.buttonCount / 2) % Self.buttonCount
            return try library.picture(
                "TIM/OPTION2.TIM", origin: Self.buttonOrigin &+ [0, row * Self.buttonSpacing],
                size: SIMD2(repeating: Self.buttonSize))
        }

        let program = try library.file("VIN/OPTION.BIN")
        words = try Dictionary(
            uniqueKeysWithValues: OptionWord.allCases.map { ($0, try program.text(at: $0.rawValue)) })
        bulletFactors = try (0..<OptionWord.bulletFactorCount).map {
            try program.text(at: OptionWord.bulletFactors + $0 * OptionWord.bulletFactorSize)
        }
    }

    package subscript(word: OptionWord) -> String { words[word] ?? "" }

    /// The file has no colors of its own.
    private static func letters(in data: Data) throws -> DiscPicture {
        let size = SmallLetters.fileSize, start = 20
        try data.check(start, size.x * size.y / 2)
        let rgba = (0..<size.x * size.y).flatMap { place -> [UInt8] in
            switch data.u8(start + place / 2) >> (place % 2 * 4) & 15 {
            case SmallLetters.face: SmallLetters.faceColor
            case SmallLetters.shade: SmallLetters.shadeColor
            default: [0, 0, 0, 0]
            }
        }
        return DiscPicture(width: size.x, height: size.y, rgba: rgba)
    }
}

extension Data {
    /// A text that ends with a zero.
    fileprivate func text(at offset: Int) throws -> String {
        try check(offset, 1)
        guard let end = self[offset...].firstIndex(of: 0) else { throw FormatError("Endless text.") }

        return String(decoding: self[offset..<end], as: UTF8.self)
    }
}
