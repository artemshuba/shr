import Foundation

/// The place of a voice on the disc: a row of `gSDXATable` in EUR bodyprog/sound/sd_dat.c.
///
/// Eight channels take turns in a stream, a sector each, so a voice is every eighth sector of its channel.
struct VoiceClip: Sendable {
    /// `s_XaItemData`: the number of the stream, and then two words with a number in their upper byte.
    private enum Row {
        static let size = 12, place = 4, length = 8
        static let numberShift = 24, valueMask = 0xff_ffff
    }

    private static let channels = 8
    /// What the driver adds to `audioLength`. Both count sixty to a second, on European discs as well.
    private static let rest = 32, fieldRate = 60
    /// SD_Call commands with these upper bits play a voice. The rest is its row.
    private static let commands = 0x1000..<0x1700, rowMask = 0xfff
    /// `gSDXATable` in BODYPROG.BIN.
    private static let table = 0x800a_a48c

    /// The place of the stream in `g_FileXaLoc`.
    let stream: Int
    private let sector, channel, file: Int
    /// Q12 seconds after which the driver ends the voice: `xaAudioLength`.
    let time: Int

    /// - Parameter command: What a map passes to SD_Call.
    init(command: Int, in program: GameProgram) throws {
        guard Self.commands.contains(command) else { throw FormatError("Unknown voice \(command).") }

        let row = program.offset(of: Self.table) + (command & Self.rowMask) * Row.size, data = program.data
        try data.check(row, Row.size)
        let place = data.u32(row + Row.place)
        stream = data.u8(row)
        sector = place & Row.valueMask
        channel = place >> Row.numberShift
        file = data.u32(row + Row.length) >> Row.numberShift
        time = ((data.u32(row + Row.length) & Row.valueMask) + Self.rest) * 4096 / Self.fieldRate
        guard stream != 0, channel < Self.channels else { throw FormatError("Unknown voice \(command).") }
    }

    /// The clip as a WAVE file.
    ///
    /// - Parameters:
    ///   - start: The first sector of the ``stream``.
    ///   - length: How many sectors the stream has.
    func wave(from start: Int, length: Int, read: (Int) throws -> Data) throws -> Data {
        var decoder = StereoXA()
        for offset in stride(from: sector, to: length, by: Self.channels) {
            let sector = try read(start + offset)
            guard sector.u8(0) == file, sector.u8(1) == channel, sector.u8(2) & 0x7f == 0x64, sector.u8(3) == 1 else {
                throw FormatError("Invalid voice XA sector.")
            }

            try decoder.append(sector)
            if sector.u8(2) & 0x80 != 0 { return decoder.wave }
        }
        throw FormatError("Missing XA end marker.")
    }
}
