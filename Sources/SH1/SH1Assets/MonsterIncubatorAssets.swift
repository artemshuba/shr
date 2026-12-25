import Foundation

/// The model, motions and tables of the Incubator, the boss at the end of MAP7_S03.
package struct MonsterIncubatorAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `MONSTER_INCUBATOR_ANIM_INFOS`
        static let tracks = 0x2379c
        /// `INCUBATOR_ANIM_INFOS`
        static let fallTracks = 0x2154c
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
        /// `D_800ECA50`
        static let ringColors = 0x2339c
        /// `D_800ED274`
        static let halos = 0x23bc4
        /// `D_800ED744`
        static let haloProfile = 0x24094
        /// The pointer to `HARRY_M7S03_ANIM_INFOS` in the header of the map.
        static let harryPairs = 0x38
        /// The pointer to the table of the rows for each state of the player. The decompilation has no name for it.
        static let harryRows = 0x3c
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

    private static let sparkCount = 3, voiceCount = 5, anchorCount = 6, colorCount = 256
    /// The rows of the halo for the fight and for its end, and the steps of the profile.
    private static let haloRows = 6...8, haloSteps = 9

    package let model: CharacterModel
    package let tracks: EnemyTracks<MonsterIncubatorMotion>
    /// What the body does in the scene after the fight.
    package let fallTracks: EnemyTracks<IncubatorMotion>
    /// The flash comes first, then three kinds of sparks.
    package let sprites: [LightningSprite]
    /// How long after the hit each spark starts, Q12 seconds.
    package let sparkDelays: [Int]
    /// Q12
    package let sparkSizes: [Int]
    package let voices: [Voice]
    /// Where lightning bends down around the boss, native Q12.
    package let anchors: [SIMD3<Int>]
    /// The color of the shock wave by its strength. 8-bit
    package let ringColors: [SIMD3<UInt8>]
    /// The light around the boss: in the fight, as it falls and as it goes out.
    package let halos: [HaloPreset]
    /// How bright the halo is from its middle to its edge, in even steps. Q12
    package let haloProfile: [Int]
    package let sheets: LightningSheets
    package let fires: FallingFireAssets
    package let angle: AngleTable
    package let root: RootTable

    init(_ library: Library, angle: AngleTable) throws {
        self.angle = angle
        root = try RootTable(library)
        model = try library.model("MAR")
        let map = try library.file("VIN/MAP7_S03.BIN")
        try map.check(0, Offset.tracks)
        tracks = try EnemyTracks(map, at: Offset.tracks, frames: model.frameCount)
        fallTracks = try EnemyTracks(map, at: Offset.fallTracks, frames: model.frameCount)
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
        ringColors = (0..<Self.colorCount).map { level in
            let at = Offset.ringColors + level * 4
            return SIMD3(UInt8(map.u8(at)), UInt8(map.u8(at + 1)), UInt8(map.u8(at + 2)))
        }
        halos = try Self.haloRows.map { try HaloPreset(map, at: Offset.halos + $0 * HaloPreset.rowSize) }
        haloProfile = (0..<Self.haloSteps).map { map.i32(Offset.haloProfile + $0 * 4) }
        sheets = try LightningSheets(library)
        fires = try FallingFireAssets(map)

        guard model.jointCount == 24, sparkDelays == [0, 819, 1638], sparkSizes == [8192, 12288, 10240],
            voices.map(\.sound) == [1680, 1681, 1682, 1683, 1682], voices.allSatisfy({ $0.rest >= 8 }),
            anchors.allSatisfy({ $0.y < 0 }), ringColors.first == .zero,
            haloProfile.first == 0x14cc, haloProfile.last == 0
        else {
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
