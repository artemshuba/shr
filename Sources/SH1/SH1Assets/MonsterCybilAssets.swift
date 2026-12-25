import Foundation

/// The model, motions and tables of Cybil under the parasite, the boss of the merry-go-round in MAP6_S04.
package struct MonsterCybilAssets: Sendable {
    /// Offsets in MAP6_S04.BIN.
    private enum Offset {
        /// Update function by character ID, 24.
        static let update = 0x1f8
        static let walkRates = 0x1ba0
        static let chaseRates = 0x1c00
        static let strolls = 0x1c60
        static let strides = 0x1c90
        static let leans = 0x1cc0
        static let horses = 0x1cd8
        static let turns = 0x1d28
        static let seats = 0x1d3c
        static let rings = 0x1d8c
        static let tracks = 0x210a4
        /// The header's pointers to Harry's rows, and to what state each one is for.
        static let harryPairs = 0x38
        static let harryRows = 0x3c
    }

    /// A horse of the merry-go-round as she uses it. Native Q12 from the middle, X and Z.
    package struct Horse: Equatable, Sendable {
        /// Where it stands.
        package let place: SIMD2<Int>
        /// Where she sits on it.
        package let seat: SIMD2<Int>
        /// Where its model looks, 4096 units a turn.
        package let turn: Int
        /// Whether it belongs to the outer ring, whose horses run the other way.
        package let isOuter: Bool

        /// Where she looks, 4096 units a turn.
        package var yaw: Int { isOuter ? turn - 2048 : turn }
    }

    private static let horseCount = 10, outerHorses = 6, leanCount = 11
    /// The numbers of points in D_800CB304, D_800CB364 and D_800CB3A4.
    private static let ringSizes = [12, 8, 4]
    /// func_800D8898 where the European disc has it. It gives the walk its rate.
    private static let rateFunction = 0x800d_a598

    /// The last key of Harry's that she needs.
    private static let harryKeys = 1084

    package let model: CharacterModel
    package let tracks: EnemyTracks<MonsterCybilMotion>
    /// How fast the walk plays at each key, Q12 keys a second: usually, and on her way around the merry-go-round.
    ///
    /// The walk has 24 keys. For one update the original can look its rate up by the key of the motion before, so both
    /// go on through what follows the tables. D_800CB178 and D_800CB118
    package let chaseRates, walkRates: [Int]
    /// How fast she goes at each key of the walk, Q12 metres a second: toward Harry, and around the merry-go-round.
    /// D_800CB208 and D_800CB1D8
    package let strides, strolls: [Int]
    /// How far she leans to a side at each key of the hold, 4096 units a turn. D_800CB238
    package let leans: [Int]
    /// The outer ones come first. D_800CB250 to D_800CB2DC
    package let horses: [Horse]
    /// Where she shows up again after she was out of sight, from the outer ring to the inner one. Native Q12 from the
    /// middle, X and Z. D_800CB304 to D_800CB3A4
    package let rings: [[SIMD2<Int>]]
    /// HBM6_S4B, Harry's clips for the fight from key 676.
    package let harryBank: Data

    init(_ library: Library) throws {
        model = try library.model("MSB")
        let map = try library.file("VIN/MAP6_S04.BIN"), keys = model.frameCount
        tracks = try EnemyTracks(map, at: Offset.tracks, frames: keys)
        guard map.u32(Offset.update) == 0x800d_a608, tracks[.walk].rateFunction == Self.rateFunction else {
            throw FormatError("Unexpected Cybil update in MAP6_S04.")
        }

        func points(_ count: Int, at start: Int) -> [SIMD2<Int>] {
            (0..<count).map { [map.i32(start + $0 * 8), map.i32(start + $0 * 8 + 4)] }
        }
        func columns(at start: Int) -> [SIMD2<Int>] {
            (0..<Self.horseCount).map { [map.i32(start + $0 * 4), map.i32(start + ($0 + Self.horseCount) * 4)] }
        }

        try Self.validateHarry(map)
        harryBank = try library.file("ANIM/HBM6_S4B.ANM")
        try harryBank.check(0, (Self.harryKeys - HeroKeys.first) * HeroAnimation.keySize)

        let steps = tracks[.walk].keys
        chaseRates = (0..<keys).map { map.i32(Offset.chaseRates + $0 * 4) }
        walkRates = (0..<keys).map { map.i32(Offset.walkRates + $0 * 4) }
        strides = steps.map { map.i16(Offset.strides + $0 * 2) }
        strolls = steps.map { map.i16(Offset.strolls + $0 * 2) }
        leans = (0..<Self.leanCount).map { map.i16(Offset.leans + $0 * 2) }
        horses = zip(columns(at: Offset.horses), columns(at: Offset.seats)).enumerated().map { index, spot in
            Horse(
                place: spot.0, seat: spot.1, turn: map.i16(Offset.turns + index * 2),
                isOuter: index < Self.outerHorses)
        }
        var start = Offset.rings
        rings = Self.ringSizes.map { count in
            defer { start += count * 8 }
            return points(count, at: start)
        }

        guard steps.lowerBound == 0, tracks[.strangle].keys.count == leans.count,
            steps.allSatisfy({ walkRates[$0] > 0 && chaseRates[$0] > walkRates[$0] && strides[$0] >= strolls[$0] })
        else {
            throw FormatError("Unexpected Cybil tables in MAP6_S04.")
        }
    }

    /// Harry's rows for player states 8, 32, 33, 36, 45 to 50 and 162.
    static func validateHarry(_ map: Data) throws {
        /// Player_VariableAnimDurationGet has the rate on the floor.
        let clips: [(keys: ClosedRange<Int>, link: Int, rate: Int?, loops: Bool)] = [
            (693...728, 10, 10, false), (923...933, 5, 10, true), (934...973, 10, 5, false), (974...997, 10, 20, false),
            (998...1021, 10, 20, false), (1022...1033, 10, nil, true), (1034...1045, 10, nil, true),
            (1046...1064, 10, 10, false), (1065...1083, 10, 10, false),
            (CarouselFinale.heroFrames, 10, 10, false),
        ]
        try validateHarry(map, clips: clips)
    }

    /// - Parameters:
    ///   - link: How fast each clip takes over from the pose before it, in parts of the pose a second.
    ///   - rate: Keys a second. Nil for a clip whose rate a function has.
    static func validateHarry(
        _ map: Data, clips: [(keys: ClosedRange<Int>, link: Int, rate: Int?, loops: Bool)]
    ) throws {
        let pairs = map.u32(Offset.harryPairs) - MapEvent.overlayBase
        let rows = map.u32(Offset.harryRows) - MapEvent.overlayBase
        let count = 40
        try map.check(rows, count * 8)

        for clip in clips {
            let found = (0..<count).contains { row in
                let item = rows + row * 8, status = map.u8(item), pair = pairs + (status - 76) * 16
                guard status >= 76, map.u16(item + 4) == clip.keys.lowerBound,
                    map.u16(item + 6) == clip.keys.upperBound, (try? map.check(pair, 32)) != nil
                else { return false }

                let successor = (clip.loops ? 0xff : status + 1) << 16
                return map.u32(pair + 8) == clip.link * 4096 && map.u16(pair + 14) == clip.keys.lowerBound
                    && map.u32(pair + 16) == (clip.loops ? 0x8004457c : 0x80044434)
                    && map.u32(pair + 20) == status + 1 + (clip.rate == nil ? 256 : 0) + successor
                    && (clip.rate.map { map.u32(pair + 24) == $0 * 4096 } ?? true)
                    && map.u16(pair + 28) == clip.keys.lowerBound && map.u16(pair + 30) == clip.keys.upperBound
            }
            guard found else { throw FormatError("Unexpected animation \(clip.keys) of Harry in MAP6_S04.") }
        }
    }

    /// The meshes to show. The right hand has a pistol in it or not, the left one never has.
    package func characterPose(_ pose: EnemyPose, isArmed: Bool) -> CharacterPose {
        pose.characterPose(showing: isArmed ? [0, 3] : [0, 2])
    }
}
