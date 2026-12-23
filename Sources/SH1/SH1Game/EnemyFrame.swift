import SHCore
import SH1Assets

/// Player values shared by every slot in one NPC pass, sampled after his update.
struct EnemyFrame {
    let step: CombatStep
    let player: TownPlayer
    let collision: TownCollision
    let difficulty: CombatDifficulty
    let armed, aiming: Bool
    let aimTime: Int
    let target: Int?
    let finisher: FinisherPlayback?
    let noise: Int
    /// Combat Test always takes place by day.
    var light = EnemyLight.day
}
