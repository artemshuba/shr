import SHCore
import SH1Assets

extension HangedScratcher: CombatEnemy {
    var blood: BloodSource? { .scratcher }
    var facing: Int { yaw }
    var hasDetectedPlayer: Bool { true }
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { state.locked }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 153 * 16) }
    var figure: EnemyFigure? {
        entrance.isHidden ? nil : EnemyFigure(model: assets.model, pose: pose.characterPose)
    }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, impulse: damage.impulse)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let senses = ScratcherSenses(light: turn.frame.light, camera: field.listener.camera)
        let contact = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(
                turn.step, player: CombatSpace.native(turn.player.position), box: turn.box,
                canAttack: turn.mayLeap, targeted: turn.targeted, collision: turn.collision,
                others: turn.obstacles, senses: senses, random: &random, spill: spill)
        }
        return contact.map {
            EnemyStrike(attack: $0.kind.attack, point: $0.point, sound: $0.kind == .ground ? .bite : .beak)
        }
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        let point = position, listener = field.listener
        for sound in entranceSounds {
            field.sounds.append(
                listener.sound(
                    .cue(sound.cue), at: CombatSpace.world(sound.place), volume: ScratcherEntrance.volume))
        }
        audio(
            delta: turn.step.delta, player: CombatSpace.native(turn.player.position), random: &field.random
        ) { cue, volume, pitch in
            field.sounds.append(listener.sound(.cue(cue), at: point, volume: volume, pitch: pitch))
        }
    }
}
