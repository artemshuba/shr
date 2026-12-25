/// What the larva sees on one update. Native Q12 axes.
struct TwinfeelerView {
    struct Harry {
        let position: SIMD3<Int>
        let yaw: Int
        /// How fast he goes and which way, which can differ from the way he faces.
        let speed, heading: Int
        let isDead: Bool
    }

    let step: CombatStep
    let harry: Harry
    /// The height of the floor under a point, X and Z.
    let floor: (SIMD2<Int>) -> Int
    /// How far a wall is from a point along a yaw, within a metre. Nil without one.
    let wall: (_ from: SIMD3<Int>, _ yaw: Int) -> Int?

    /// Whether the original would run a frame now.
    var poll: Bool { step.control > 0 }
}
