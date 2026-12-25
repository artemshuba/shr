import Foundation

/// The names of the people who have made the game, from STF_ROLL.BIN and FONT24.TIM.
package struct StaffRoll: Sendable {
    /// A letter of ``font``. Both places are those of its upper left corner.
    package struct Glyph: Equatable, Sendable {
        package let corner: SIMD2<Int>
        package let size: Int
        /// In pixels from the middle of the picture and from the top of the line.
        package let place: SIMD2<Int>
    }

    /// How the names go with the song of an ending. The times are in pictures of ``rate``.
    package struct Ending: Equatable, Sendable {
        /// The song, by its number for SD_Call.
        package let song: Int
        /// The names wait this long, as a negative time.
        package let start: Int
        /// The last name is at the lower edge then.
        package let length: Int
    }

    /// Pictures in a second.
    package static let rate = 50

    /// By `e_GameEnding`. No map uses the first one.
    package let endings: [Ending]
    /// Many of the lines are empty.
    package let lines: [[Glyph]]
    /// The name of the studio, which comes last and stays in the middle.
    package let studio: [Glyph]
    package let font: Atlas

    /// The addresses of the PAL program.
    private enum Address {
        /// The start of STF_ROLL.BIN.
        static let base = 0x801e_2600
        /// `D_801E5558`, `g_CreditList` and `D_801E5BD0`
        static let endings = 0x801e_5560, lines = 0x801e_5598, studio = 0x801e_5bd8
        /// `D_801E5C20` and `g_Credits_Widths`
        static let lineCount = 0x801e_5c28, widths = 0x801e_5c2c
    }

    /// `s_801E5558`
    private enum EndingLayout {
        static let count = 6, size = 6
        static let start = 2, length = 4
    }

    /// The disc has 400.
    private static let mostLines = 1000

    /// - Parameter program: STF_ROLL.BIN
    init(program: Data, font: Atlas) throws {
        func offset(_ address: Int) -> Int { address - Address.base }

        guard font.width == 256, font.height == 256, font.palettes == 1 else {
            throw FormatError("Invalid FONT24 atlas.")
        }

        try program.check(offset(Address.widths), StaffText.codes * 2)
        let count = program.u32(offset(Address.lineCount))
        guard (1...Self.mostLines).contains(count) else { throw FormatError("Invalid number of names.") }

        try program.check(offset(Address.lines), count * 4)
        endings = (0..<EndingLayout.count).map { index in
            let row = offset(Address.endings) + index * EndingLayout.size
            return Ending(
                song: program.u16(row), start: program.i16(row + EndingLayout.start),
                length: program.i16(row + EndingLayout.length))
        }

        var text = StaffText(widths: (0..<StaffText.codes).map { program.i16(offset(Address.widths) + 2 * $0) })
        func glyphs(at address: Int) throws -> [Glyph] {
            let start = offset(address)
            try program.check(start, 1)
            return text.lay(out: Array(program[start...].prefix { $0 != 0 }))
        }
        lines = try (0..<count).map { index in
            // The last line has no text. The console reads the start of its memory then, which has no letters either.
            let address = program.u32(offset(Address.lines) + 4 * index)
            return address == 0 ? [] : try glyphs(at: address)
        }
        studio = try glyphs(at: Address.studio)
        self.font = font
    }
}

extension Library {
    func staffRoll() throws -> StaffRoll {
        try StaffRoll(program: file("VIN/STF_ROLL.BIN"), font: Atlas(file("TIM/FONT24.TIM")))
    }
}
