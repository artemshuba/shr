import SHCore
import SH1Assets

extension Bloodsucker: CombatEnemy {
    /// CHARA_FILE_INFOS row 21, -0.7 m in Q8.
    private static let cameraLift = 179 * 16

    var blood: BloodSource? { .bloodsucker }
    var facing: Int { yaw }
    var isAlive: Bool { true }
    var lowAimPriority: Bool { false }
    var hasDetectedPlayer: Bool { false }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var figure: EnemyFigure? { EnemyFigure(model: assets.model, pose: pose.characterPose) }

    /// Hits sound and bleed, and that is all.
    mutating func take(_ damage: EnemyDamage) {}

    /// The original tests the bite once per displayed frame. SHR does it on the PAL poll, so the damage of a touch
    /// and its blood do not depend on the rate of the simulation.
    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        advance(player: CombatSpace.native(turn.player.position), delta: turn.step.delta)
        guard turn.step.control > 0, !harry.dead, let target = turn.harry(harry).inner,
            let contact = bite(target, collision: turn.collision)?.contacts.first
        else { return nil }

        return EnemyStrike(attack: Self.bite, point: contact.point, sound: .bite)
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        guard worm == 0 else { return }

        let sounds = sing(delta: turn.step.delta), player = turn.player.position
        field.loop(.wormHum, at: position, volume: sounds.hum, player: player)
        switch sounds.gurgle {
        case .play(let volume): field.loop(.wormGurgle, at: position, volume: volume, player: player)
        case .stop: field.stopLoop(.wormGurgle)
        case .keep, nil: break
        }
    }
}
