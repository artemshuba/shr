/// What one update tells a Larval Stalker about Harry.
struct LarvalStalkerView {
    /// Native Q12 position.
    let point: SIMD3<Int>
    /// Q12 metres a second. It fears haste, not Harry himself.
    let pace: Int
    /// Radius of his cylinder, Q12.
    let radius: Int
    let light: EnemyLight
    /// CharaGroupFlag_0. A Stalker holds Harry, so it keeps its distance.
    let held: Bool
    let step: CombatStep
}
