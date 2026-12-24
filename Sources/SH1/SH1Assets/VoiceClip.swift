import Foundation

/// The places of the voices on the disc that the maps speak with.
///
/// Rows 1...52 of `gSDXATable` in EUR bodyprog/sound/sd_dat.c, all in one stream. Eight channels take turns there, a
/// sector each, so a voice is every eighth sector of its channel.
struct VoiceClip: Sendable {
    static let stream = "XA/05_02152.XA"
    static let streamLength = 2152
    static let channels = 8
    /// SD_Call commands with these upper bits play a voice. The rest is its row.
    private static let command = 0x1000

    let sector, channel, file: Int

    /// Nil for a command that plays no voice of the stream.
    init?(command: Int) {
        let row = command & 0xfff
        guard command & 0xf000 == Self.command, Self.table.indices.contains(row - 1) else { return nil }

        (sector, channel, file) = Self.table[row - 1]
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
