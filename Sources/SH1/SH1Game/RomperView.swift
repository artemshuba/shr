/// What one update tells JACK about Harry.
struct RomperView {
    let player: RomperTarget
    let noise: Int
    let difficulty: CombatDifficulty
    /// Harry is alive and unprotected, and no other Romper is in a jump.
    let canLeap: Bool
    let step: CombatStep
    var light = EnemyLight.day
}
