import SH1Assets

/// What one update tells a puppet about Harry.
struct PuppetView {
    /// Native Q12 position.
    let point: SIMD3<Int>
    let yaw: Int
    let noise: Int
    let light: EnemyLight
    /// Q12. Zero stops new attacks. Below zero the puppet turns away from him.
    let health: Int
    /// CharaFlag_Unk4. A slash then stays slow.
    let protected: Bool
    /// func_80070320. Any enemy holds Harry.
    let held: Bool
    /// attackReceived. Harry has yet to react to an attack, whoever made it, or is still in a hold.
    let struck: Bool
    /// sharedFunc_800CF90C. Another puppet stands nearby, so this one grabs instead of slashing.
    let accompanied: Bool
    let step: CombatStep
}
