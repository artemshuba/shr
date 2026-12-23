import SH1Assets

/// What one update tells a Stalker about Harry.
struct StalkerView {
    /// Native Q12 position.
    let point: SIMD3<Int>
    let yaw: Int
    /// StalkerForesight.lead
    let lead: SIMD2<Int>
    let noise: Int
    let light: EnemyLight
    let alive: Bool
    /// CharaFlag_Unk4. Enemies may not start an attack.
    let protected: Bool
    /// Another enemy holds Harry, or another Stalker is about to.
    let held: Bool
    /// CharaGroupFlag_0. Another Stalker reaches for Harry or holds him.
    var grabbed = false
    /// attackReceived. Harry has yet to react to an attack, or is still in a hold.
    var struck = false
    let step: CombatStep

    var spot: SIMD2<Int> { [point.x, point.z] }
}
