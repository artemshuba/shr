import Foundation

/// The model, motions and tables of the Incubator, the boss at the end of MAP7_S03.
package struct MonsterIncubatorAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `MONSTER_INCUBATOR_ANIM_INFOS`
        static let tracks = 0x2379c
        /// `INCUBATOR_ANIM_INFOS`
        static let fallTracks = 0x2154c
        /// `D_800ECA50`
        static let ringColors = 0x2339c
        /// The pointer to `HARRY_M7S03_ANIM_INFOS` in the header of the map.
        static let harryPairs = 0x38
        /// The pointer to the table of the rows for each state of the player. The decompilation has no name for it.
        static let harryRows = 0x3c
    }

    private static let colorCount = 256
    /// `field_E` of its bolts and sparks picks the second palette.
    private static let palette = 1

    package let model: CharacterModel
    package let tracks: EnemyTracks<MonsterIncubatorMotion>
    /// What the body does in the scene after the fight.
    package let fallTracks: EnemyTracks<IncubatorMotion>
    /// The color of the shock wave by its strength. 8-bit
    package let ringColors: [SIMD3<UInt8>]
    package let lightning: LightningAssets

    init(_ library: Library, angle: AngleTable) throws {
        model = try library.model("MAR")
        let map = try library.file("VIN/MAP7_S03.BIN")
        try map.check(0, Offset.tracks)
        tracks = try EnemyTracks(map, at: Offset.tracks, frames: model.frameCount)
        fallTracks = try EnemyTracks(map, at: Offset.fallTracks, frames: model.frameCount)
        ringColors = (0..<Self.colorCount).map { level in
            let at = Offset.ringColors + level * 4
            return SIMD3(UInt8(map.u8(at)), UInt8(map.u8(at + 1)), UInt8(map.u8(at + 2)))
        }
        lightning = try LightningAssets(library, map: map, palette: Self.palette, angle: angle)

        guard model.jointCount == 24, ringColors.first == .zero else {
            throw FormatError("Unexpected Incubator tables in MAP7_S03.")
        }
        try Self.validateHarry(map)
    }

    /// Harry's row for state 200, the shock, and for his death. The bank of MAP6_S04 has the same movements 4 keys
    /// later.
    private static func validateHarry(_ map: Data) throws {
        let pairs = map.u32(Offset.harryPairs) - MapEvent.overlayBase
        let rows = map.u32(Offset.harryRows) - MapEvent.overlayBase
        let clips: [(row: Int, state: Int, keys: ClosedRange<Int>, rate: Int)] = [
            (1, 200, 678...688, 15), (2, 202, 689...724, 10),
        ]
        try map.check(rows, 3 * 8)
        for clip in clips {
            let row = rows + clip.row * 8, status = map.u8(row), pair = pairs + (status - 76) * 16
            guard map.u16(row + 2) == clip.state, map.u16(row + 4) == clip.keys.lowerBound,
                map.u16(row + 6) == clip.keys.upperBound, status >= 76, (try? map.check(pair, 32)) != nil,
                map.u32(pair + 8) == 10 * 4096, map.u32(pair + 24) == clip.rate * 4096
            else {
                throw FormatError("Unexpected animation \(clip.keys) of Harry in MAP7_S03.")
            }
        }
    }
}
