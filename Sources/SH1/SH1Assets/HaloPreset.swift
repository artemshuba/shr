import Foundation

/// One look of the light around the boss at the end of the game, a row of `D_800ED274` in MAP7_S03.
package struct HaloPreset: Sendable {
    /// A point that a cone of light hangs on.
    package enum Place: Equatable, Sendable {
        /// Native Q12
        case fixed(SIMD3<Int>)
        /// `D_800F4B30`, which follows a joint of the boss.
        case boss
    }

    /// Half of the light, `s_800F4B40_1C` in the decompilation. It fades from its near end to its far one.
    package struct Cone: Sendable {
        package struct End: Sendable {
            package let place: Place
            /// Added to the height of the place, native Q12.
            package let height: Int
            /// How fast it goes to its place at most, Q12 of the way a second.
            package let speed: Int
        }

        package let near, far: End
        /// Q12
        package let radius: Int
        /// How bright its middle is, Q12, and how fast this changes in a second.
        package let brightness, fading: Int
        /// The brightest that it gets, 8 bits.
        package let limit: Int
        /// How fast it grows at most, Q12 a second.
        package let growth: Int
        /// Whether it looks smaller from far away.
        package let shrinks: Bool
    }

    package static let coneCount = 2
    /// Bytes of a row, of the part before the cones and of a cone.
    static let rowSize = 68
    private static let headSize = 4, coneSize = 32

    /// Whether the light changes to it at once.
    package let isInstant: Bool
    package let cones: [Cone]

    /// - Parameter row: The offset of the row in the map.
    init(_ map: Data, at row: Int) throws {
        try map.check(row, Self.rowSize)
        isInstant = map.i32(row) != 0
        cones = try (0..<Self.coneCount).map { index in
            let start = row + Self.headSize + index * Self.coneSize
            return Cone(
                near: .init(
                    place: try Self.place(map, at: start), height: map.i32(start + 4), speed: map.i16(start + 28)),
                far: .init(
                    place: try Self.place(map, at: start + 8), height: map.i32(start + 12),
                    speed: map.i16(start + 26)),
                radius: map.i16(start + 16), brightness: map.i16(start + 18), fading: map.i16(start + 22),
                limit: map.i16(start + 20), growth: map.i16(start + 24), shrinks: map.i16(start + 30) != 0)
        }
    }

    /// The memory of ``Place/boss`` begins behind the file.
    private static func place(_ map: Data, at field: Int) throws -> Place {
        let offset = map.u32(field) - MapEvent.overlayBase
        guard offset < map.count else { return .boss }

        try map.check(offset, 12)
        return .fixed([map.i32(offset), map.i32(offset + 4), map.i32(offset + 8)])
    }
}
