/// What the Split Head sees of Harry on one update. Native Q12 axes.
struct SplitHeadView {
    let step: CombatStep
    let player: SIMD3<Int>
    let difficulty: CombatDifficulty

    /// Whether the original would run a frame now. Chances and events of one frame wait for it.
    var poll: Bool { step.control > 0 }
}
