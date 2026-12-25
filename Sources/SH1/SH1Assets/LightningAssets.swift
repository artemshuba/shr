import Foundation

/// The tables of the lightning that both bosses at the end of MAP7_S03 throw.
package struct LightningAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `D_800EC1B8`, `D_800EC224`, `D_800EC26C` and `D_800EC2B4`
        static let sprites = [0x22b04, 0x22b70, 0x22bb8, 0x22c00]
        /// `D_800EC758`
        static let sparkDelays = 0x230a4
        /// `D_800EC764`
        static let sparkSizes = 0x230b0
        /// `D_800EC770`
        static let voices = 0x230bc
        /// `D_800EC798`
        static let anchors = 0x230e4
    }

    /// A sound of the lightning. It waits a while until it sounds again.
    package struct Voice: Equatable, Sendable {
        package let sound: Int
        /// Q8
        package let volume: Int
        /// The shortest wait, Q12 seconds.
        package let rest: Int
        /// The wait before the first sound, Q12 seconds.
        package let start: Int
    }

    /// How many palettes the bolts, the sparks and the flash have, one for each boss.
    static let palettes = 2
    private static let sparkCount = 3, voiceCount = 5, anchorCount = 6

    /// The flash comes first, then three kinds of sparks.
    package let sprites: [LightningSprite]
    /// How long after the hit each spark starts, Q12 seconds.
    package let sparkDelays: [Int]
    /// Q12
    package let sparkSizes: [Int]
    package let voices: [Voice]
    /// Where lightning bends down around the boss, native Q12.
    package let anchors: [SIMD3<Int>]
    /// The palette of the bolts, the sparks and the flash.
    package let palette: Int
    package let angle: AngleTable
    package let root: RootTable

    /// - Parameters:
    ///   - map: MAP7_S03.BIN.
    ///   - palette: The palette of the bolts, the sparks and the flash. Each boss has its own.
    init(_ library: Library, map: Data, palette: Int, angle: AngleTable) throws {
        self.angle = angle
        root = try RootTable(library)
        try map.check(0, Offset.anchors + Self.anchorCount * 16)
        sprites = try Offset.sprites.map { try LightningSprite(map, at: $0) }
        sparkDelays = (0..<Self.sparkCount).map { map.i32(Offset.sparkDelays + $0 * 4) }
        sparkSizes = (0..<Self.sparkCount).map { map.i32(Offset.sparkSizes + $0 * 4) }
        voices = (0..<Self.voiceCount).map { index in
            let row = Offset.voices + index * 8
            return Voice(
                sound: map.u16(row), volume: map.i16(row + 2), rest: map.i16(row + 4), start: map.i16(row + 6))
        }
        anchors = (0..<Self.anchorCount).map { index in
            let row = Offset.anchors + index * 16
            return SIMD3(map.i32(row), map.i32(row + 4), map.i32(row + 8))
        }
        self.palette = palette

        guard sparkDelays == [0, 819, 1638], sparkSizes == [8192, 12288, 10240],
            voices.map(\.sound) == [1680, 1681, 1682, 1683, 1682], voices.allSatisfy({ $0.rest >= 8 }),
            anchors.allSatisfy({ $0.y < 0 })
        else { throw FormatError("Unexpected tables of lightning in MAP7_S03.") }
    }
}
