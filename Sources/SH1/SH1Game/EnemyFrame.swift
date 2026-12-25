import SHCore
import SH1Assets

/// Player values shared by every slot in one NPC pass, sampled after his update.
struct EnemyFrame {
    let step: CombatStep
    let player: TownPlayer
    var collision: TownCollision
    let difficulty: CombatDifficulty
    let armed, aiming: Bool
    let aimTime: Int
    let target: Int?
    let finisher: FinisherPlayback?
    let noise: Int
    var light = EnemyLight.day
    /// `Inventory_GunsAvailableCheck`. Whether a gun that Harry carries still has rounds.
    var hasRounds = true
    /// The joint of Harry's chest, native Q8. Only for a poll with someone who aims at it.
    var chest: SIMD3<Int>?
}
