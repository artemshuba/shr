import Foundation

/// The places of the voices on the disc that the maps speak with.
///
/// Rows of `gSDXATable` in EUR bodyprog/sound/sd_dat.c. Eight channels take turns in a stream, a sector each, so a
/// voice is every eighth sector of its channel.
struct VoiceClip: Sendable {
    /// A file with the voices of many scenes.
    struct Stream: Sendable {
        /// Rows 1...52, which the opening and the café play.
        static let dialogue = Self(path: "XA/05_02152.XA", length: 2152)
        /// Harry's end in the jaws of the Split Head.
        static let jaws = Self(path: "XA/40_10384.XA", length: 10384)

        let path: String
        /// In sectors.
        let length: Int
    }

    private static let channels = 8
    /// The row of command 4731.
    private static let swallowed = 635
    /// SD_Call commands with these upper bits play a voice. The rest is its row.
    private static let command = 0x1000

    let stream: Stream
    private let sector, channel, file: Int

    /// Nil for a command that plays none of the voices here.
    init?(command: Int) {
        let row = command & 0xfff
        guard command & 0xf000 == Self.command else { return nil }

        if row == Self.swallowed {
            stream = .jaws
            (sector, channel, file) = (5405, 5, 15)
            return
        }
        guard Self.table.indices.contains(row - 1) else { return nil }

        stream = .dialogue
        (sector, channel, file) = Self.table[row - 1]
    }

    /// The clip as a WAVE file.
    /// - Parameter start: The first sector of the ``stream``.
    func wave(from start: Int, read: (Int) throws -> Data) throws -> Data {
        var decoder = StereoXA()
        for offset in stride(from: sector, to: stream.length, by: Self.channels) {
            let sector = try read(start + offset)
            guard sector.u8(0) == file, sector.u8(1) == channel, sector.u8(2) & 0x7f == 0x64, sector.u8(3) == 1 else {
                throw FormatError("Invalid voice XA sector.")
            }

            try decoder.append(sector)
            if sector.u8(2) & 0x80 != 0 { return decoder.wave }
        }
        throw FormatError("Missing XA end marker.")
    }

    private static let table: [(sector: Int, channel: Int, file: Int)] = [
        (0, 0, 1), (1, 1, 1), (2, 2, 1), (3, 3, 1), (4, 4, 1), (5, 5, 1), (6, 6, 1), (7, 7, 1),
        (527, 7, 2), (582, 6, 2), (612, 4, 2), (613, 5, 2), (619, 3, 2), (706, 2, 2), (737, 1, 2), (904, 0, 2),
        (1047, 7, 3), (1059, 3, 3), (1094, 6, 3), (1101, 5, 3), (1108, 4, 3), (1138, 2, 3), (1145, 1, 3), (1264, 0, 3),
        (1399, 7, 4), (1411, 3, 4), (1438, 6, 4), (1445, 5, 4), (1452, 4, 4), (1457, 1, 4), (1458, 2, 4), (1568, 0, 4),
        (1687, 7, 5), (1690, 2, 5), (1691, 3, 5), (1693, 5, 5), (1697, 1, 5), (1700, 4, 5), (1702, 6, 5), (1792, 0, 5),
        (1886, 6, 6), (1889, 1, 6), (1892, 4, 6), (1909, 5, 6), (1911, 7, 6), (1914, 2, 6), (1915, 3, 6), (1968, 0, 6),
        (2036, 4, 7), (2039, 7, 7), (2042, 2, 7), (2043, 3, 7),
    ]
}
