import SHCore
import SH1Assets

extension Groaner: CombatEnemy {
    var blood: BloodSource? { .groaner }
    var facing: Int { movement.yaw }
    var body: BodyVolume { form.body(self) }
    var cylinder: ActorCylinder { form.cylinder(self) }
    // charaGroupFlags[3] admits just one Groaner until landing or interruption.
    var leaping: Bool { attacking }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 179 * 16) }

    var figure: EnemyFigure? {
        form.model.map {
            EnemyFigure(
                model: $0, pose: $0.groanerPose(sample: sample, flex: flex), position: position, yaw: yaw,
                height: form.height)
        }
    }

    mutating func take(_ damage: EnemyDamage) {
        hit(damageQ12: damage.amountQ12, heading: damage.heading, impulse: damage.impulse)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let bite = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(
                turn.step, towards: turn.player.position, awake: turn.awake, canAttack: turn.mayLeap,
                collision: turn.collision, random: &random, actors: turn.obstacles, noise: turn.frame.noise,
                targeted: turn.targeted, cylinder: cylinder,
                playerCylinder: .harry(turn.player.position, box: turn.box),
                difficulty: turn.frame.difficulty, light: turn.frame.light, spill: spill)
        }
        return bite.map {
            EnemyStrike(
                attack: .bite, points: $0.contacts.map(\.point), sound: .bite, push: CombatSpace.native($0.impulse))
        }
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        let point = position, listener = field.listener
        audio(delta: turn.step.delta, random: &field.random) { cue, volume, pitch in
            field.sounds.append(listener.sound(.cue(cue), at: point, volume: volume, pitch: pitch))
        }
    }
}
