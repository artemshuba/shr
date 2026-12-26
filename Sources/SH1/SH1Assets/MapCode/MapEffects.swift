import simd

/// What the functions of the last room draw themselves in one picture: the fire, the embers, the star, the lightning, the
/// light around the boss and the snow. The axes are those of the original, with Y down.
package struct MapEffects: Sendable {
    /// A spark, a flash or a flame.
    package struct Picture: Sendable {
        /// Its place among all of them, which tells it apart from the others as long as it lasts.
        package let slot: Int
        /// Q12
        package let position: SIMD3<Int>
        package let frame: LightningSprite.Frame
        /// Q12
        package let size: Int
        /// 8 bits
        package let light: Int
        package let palette: Int
        /// How far it leans from the vertical, 4096 units a turn. Nil for a picture that lies flat on the screen.
        package let lean: Int?
        /// Whether it is a flame on the ground.
        package let isGroundFire: Bool
    }

    /// One bolt of lightning, `s_800F3DAC` in the decompilation, from its tail to its head.
    package struct Bolt: Sendable {
        package struct Segment: Sendable {
            /// Q12 rows, and a place in Q8.
            package let bone: CombatBone
            /// How far the picture is turned around the way, 4096 units a turn.
            package let roll: Int
            /// 8 bits
            package let light: Int
        }

        /// The first one only gives the second one its start.
        package let segments: [Segment]
        /// The place of the first segment in the bolt.
        package let tail: Int
        /// The width of the picture, Q12.
        package let width: Int
    }

    /// Light on a coarse grid over the screen.
    package struct Grid: Sendable {
        package enum Look: Sendable, CaseIterable { case embers, beam, splash }

        package let look: Look
        /// 8 bits, row by row.
        package let levels: [UInt8]
        package let columns, rows: Int
        /// The first corner from the middle of the screen or from the place, and the distance between two of them.
        /// Pixels of the console
        package let corner: SIMD2<Int>, cell: Int
        /// Where it is in the room, Q8.
        package let place: SIMD3<Int>
        /// Whether the corner is counted from the place on the screen.
        package let followsPlace: Bool
    }

    package struct Star: Sendable {
        /// Q8
        package let place: SIMD3<Int>
        /// How far its longest spikes have turned, 4096 units a turn.
        package let angle: Int
    }

    /// One half of the light around the boss, `s_800F4B40_1C`.
    package struct Cone: Sendable {
        /// The middle of its bright end and of its dark one, Q12.
        package let near, far: SIMD3<Int>
        /// Q12
        package let radius, brightness: Int
        /// The brightest that it gets, 8 bits.
        package let limit: Int
        /// Whether it looks smaller from far away.
        package let shrinks: Bool
    }

    package internal(set) var pictures = [Picture]()
    package internal(set) var bolts = [Bolt]()
    /// The palette of the bolts, one for each boss.
    package internal(set) var boltPalette = 0
    package internal(set) var grids = [Grid]()
    package internal(set) var stars = [Star]()
    package internal(set) var halo = [Cone]()
    package internal(set) var snows = false
    /// Whether half of the last picture stays in the new one.
    package internal(set) var leavesTrail = false
    package internal(set) var afterimage: Afterimage?
    /// Whether a scene has kept this picture beside the screen.
    var keepsPicture = false
    /// Whether a scene shows the picture out of focus: four times, each a pixel away from its place.
    package internal(set) var isSoft = false

    package init() {}
}
