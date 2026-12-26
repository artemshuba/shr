import SH1Assets
@testable import SH1Game

extension WeaponController {
    /// Turns to the target and attacks from the same spot, for a Harry who stands still.
    mutating func attackInPlace(
        _ step: CombatStep, _ player: inout TownPlayer, collision: TownCollision, rig: CombatRig,
        enemies: inout CombatEnemyGroup, field: inout CombatField
    ) {
        let sight = turnToTarget(
            step, &player, controls: [], collision: collision, raiseTrace: nil, rig: rig, enemies: enemies)
        _ = attack(step, player, sight: sight, rig: rig, enemies: &enemies, field: &field)
    }
}
