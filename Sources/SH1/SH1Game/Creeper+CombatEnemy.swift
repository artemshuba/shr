import SHCore
import SH1Assets

extension Creeper: CombatEnemy {
    var blood: BloodSource? { .creeper }
    var finishRadius: Int { 2662 }
    var facing: Int { yaw }
    var lowAimPriority: Bool { down && healthQ12 > 0 }
    var hasDetectedPlayer: Bool { state.detected }
    var leaping: Bool { state.locked }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 128 * 16) }
    var figure: EnemyFigure? { EnemyFigure(model: assets.model, pose: pose.characterPose) }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, impulse: damage.impulse)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let origin = positionQ12
        let result = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(
                turn.step, player: CombatSpace.native(turn.player.position), box: turn.box,
                noise: turn.frame.noise, light: turn.frame.light, canAttack: turn.mayLeap, targeted: turn.targeted,
                collision: turn.collision, others: turn.obstacles, pending: &pack.pendingReplies,
                random: &random, spill: spill)
        }
        // Calls and cues start where the update began.
        if let signal = result.signal { pack.send(EnemyPack.Call(signal: signal, origin: origin)) }
        if let cue = result.cue { field.play(.cue(cue), at: CombatSpace.world(origin), volume: 128) }
        return result.contact.map { EnemyStrike(attack: CreeperBite.attack, point: $0, sound: .beak) }
    }

    mutating func hear(_ call: EnemyPack.Call, pack: inout EnemyPack) {
        state.listen(call.signal, offset: positionQ12 &- call.origin, pending: &pack.pendingReplies)
    }
}
