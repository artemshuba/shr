import Foundation

/// The model, motions and tables of the Twinfeeler, the larva under the mall in MAP4_S03.
package struct TwinfeelerAssets: Sendable {
    /// Offsets in MAP4_S03.BIN.
    private enum Offset {
        /// Update function by character ID, 20.
        static let update = 0x1e8
        static let crossingJoints = 0x129c
        static let crossingHeights = 0x12ac
        static let dust = 0x11484
        static let tracks = 0x118bc
        static let traits = 0x11bbc
        static let grid = 0x11bd4
        static let arena = 0x11c3c
        static let neighbors = 0x11c4c
        static let meshGroups = 0x11c64
        static let rising = 0x11ca8
        static let sinking = 0x11d28
        static let bodies = 0x11dcc
        static let end = 0x11dd0
    }

    /// What a hit does in one motion.
    package struct Trait: OptionSet, Sendable {
        /// The motion goes on. Without it the larva recoils.
        package static let steady = Trait(rawValue: 1)
        /// The body is up already or under the floor, so a deadly hit first makes it rear.
        package static let rears = Trait(rawValue: 2)

        package let rawValue: Int

        package init(rawValue: Int) { self.rawValue = rawValue }
    }

    /// A joint whose way through the floor throws up dust.
    package struct Crossing: Equatable, Sendable {
        package let joint: Int
        /// Native height, Q8.
        package let height: Int
    }

    /// The columns of the arena's grid along X, 2 m each.
    package static let columns = 9
    /// The rows of the arena's grid along Z, 2 m each.
    package static let rows = 5
    /// 14, the end of the front.
    package static let head = 14
    private static let crossingCount = 16
    private static let groupCount = 11, groupSize = 6
    private static let bodyCount = 4
    /// Keys 0 to 31 rise and keys 32 to 72 sink.
    private static let risingKeys = 0..<32, sinkingKeys = 32..<73
    private static let dustLevels = 256

    package let model: CharacterModel
    package let tracks: EnemyTracks<TwinfeelerMotion>
    package let sprites: TwinfeelerSprites
    /// D_800CA814 and D_800CA824.
    package let crossings: [Crossing]
    /// The color of the dust by its density, D_800DAA58. 8-bit
    package let dust: [SIMD3<UInt8>]
    /// The part of the arena where the larva stays above the floor, native Q8. D_800DB210
    package let arena: (origin: SIMD2<Int>, size: SIMD2<Int>)
    /// Which three neighbours of a cell lie ahead of each of the eight directions, counted 0 to 8 along X first.
    /// D_800DB220
    package let neighbors: [Int]
    /// The joints of the four bodies behind the head that Harry cannot walk through. D_800DB3A0
    package let bodies: [Int]
    /// D_800DB190
    private let traits: [Trait]
    /// The cells that it cannot come up in, D_800DB1A8.
    private let blocked: [Bool]
    /// The meshes of each part from the head to the tail, by their ILM numbers. D_800DB238
    private let groups: [Set<Int>]
    /// The number of parts above the floor by key, D_800DB27C, and of those below it, D_800DB2FC.
    private let risen: [Int], sunk: [Int]

    init(_ library: Library) throws {
        model = try library.model("WRM")
        let map = try library.file("VIN/MAP4_S03.BIN")
        try map.check(0, Offset.end)
        guard map.u32(Offset.update) == 0x800d_7cd0 else {
            throw FormatError("Unexpected Twinfeeler update in MAP4_S03.")
        }

        tracks = try EnemyTracks(map, at: Offset.tracks, frames: model.frameCount)
        sprites = try TwinfeelerSprites(library)
        crossings = (0..<Self.crossingCount).map {
            Crossing(joint: map.u8(Offset.crossingJoints + $0), height: map.i32(Offset.crossingHeights + $0 * 4))
        }
        dust = (0..<Self.dustLevels).map { level in
            let at = Offset.dust + level * 4
            return SIMD3(UInt8(map.u8(at)), UInt8(map.u8(at + 1)), UInt8(map.u8(at + 2)))
        }
        let rectangle = (0..<4).map { map.i32(Offset.arena + $0 * 4) }
        arena = ([rectangle[0], rectangle[1]], [rectangle[2], rectangle[3]])
        neighbors = (0..<24).map { map.u8(Offset.neighbors + $0) }
        bodies = (0..<Self.bodyCount).map { map.u8(Offset.bodies + $0) }
        traits = (0..<24).map { Trait(rawValue: map.u8(Offset.traits + $0) & 3) }
        blocked = (0..<Self.columns * Self.rows).map { map.u8(Offset.grid + $0) & 1 != 0 }
        groups = (0..<Self.groupCount).map { row in
            let numbers = (0..<Self.groupSize).map { map.u8(Offset.meshGroups + row * Self.groupSize + $0) }
            return Set(numbers.prefix { $0 != 255 })
        }
        risen = Self.risingKeys.indices.map { map.i32(Offset.rising + $0 * 4) }
        sunk = Self.sinkingKeys.indices.map { map.i32(Offset.sinking + ($0 - Self.sinkingKeys.lowerBound) * 4) }

        let joints = crossings.map(\.joint) + bodies + [Self.head], parts = 0...Self.groupCount
        guard joints.allSatisfy({ (0..<model.jointCount).contains($0) }), neighbors.allSatisfy({ $0 < 9 && $0 != 4 }),
            (risen + sunk).allSatisfy(parts.contains), arena.size.min() > 0
        else {
            throw FormatError("Unexpected Twinfeeler tables in MAP4_S03.")
        }
    }

    package func trait(of motion: TwinfeelerMotion) -> Trait { traits[motion.rawValue] }

    /// Whether the larva can come up in a cell of the arena.
    package func isOpen(column: Int, row: Int) -> Bool {
        (0..<Self.columns).contains(column) && (0..<Self.rows).contains(row) && !blocked[column * Self.rows + row]
    }

    /// func_800D48CC. Whether a point is on the soft floor, native X and Z in Q8. The larva stays above it.
    package func isSoft(_ point: SIMD2<Int>) -> Bool {
        let offset = point &- arena.origin
        return offset.min() > 0 && offset.x < arena.size.x && offset.y < arena.size.y
    }

    /// func_800D59EC. The parts that are still or already under the floor are not drawn.
    package func characterPose(_ pose: EnemyPose, key: Int) -> CharacterPose {
        let hidden: ArraySlice<Set<Int>> =
            if Self.risingKeys.contains(key) {
                groups[risen[key]...]
            } else if Self.sinkingKeys.contains(key) {
                groups[..<sunk[key - Self.sinkingKeys.lowerBound]]
            } else {
                []
            }
        return pose.characterPose(showing: groups.reduce(into: Set()) { $0.formUnion($1) }.subtracting(hidden.joined()))
    }
}
