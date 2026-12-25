/// What the moth sees on one update. Native Q12 axes.
struct FloatstingerView {
    struct Harry {
        let position: SIMD3<Int>
        /// How far his inner volume is from him, X and Z.
        let box: SIMD2<Int>
        /// Nobody holds him and he gets no blow, CharaFlag_Unk4.
        let isVulnerable: Bool
        let isDead: Bool
    }

    let step: CombatStep
    let harry: Harry
    let difficulty: CombatDifficulty
    /// Collision_WallDetect. What is left of a way after everything that is in it.
    let move: (_ body: ActorCylinder, _ from: SIMD3<Int>, _ way: SIMD3<Int>) -> SIMD3<Int>
    /// Ray_GeomAndCharaTraceGet. Whether anything is between a point and its end.
    let isBlocked: (_ from: SIMD3<Int>, _ way: SIMD3<Int>) -> Bool

    /// Whether the original would run a frame now.
    var poll: Bool { step.control > 0 }
}
