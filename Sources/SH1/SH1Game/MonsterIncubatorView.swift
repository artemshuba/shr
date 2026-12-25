/// What the Incubator sees on one update. Native axes, Q12 unless noted.
struct MonsterIncubatorView {
    struct Harry {
        let position: SIMD3<Int>
        /// The joint of his chest, Q8.
        let chest: SIMD3<Int>
        let isDead: Bool
    }

    let step: CombatStep
    let harry: Harry
    let difficulty: CombatDifficulty
    /// `Inventory_GunsAvailableCheck`. Whether he has any rounds left.
    let hasRounds: Bool
    /// Whether a point is in front of the camera, Q8.
    let isAhead: (SIMD3<Int>) -> Bool
    /// RotTransPers. Where a point of the wave is on the screen, in pixels from its middle. The point is on a plane
    /// that stands at a place with a yaw. Both are Q8.
    let project: (_ point: SIMD2<Int>, _ place: SIMD3<Int>, _ yaw: Int) -> SIMD2<Int>

    /// Whether the original would run a frame now.
    var poll: Bool { step.control > 0 }
}
