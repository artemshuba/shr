import SHCore
import SH1Assets

extension Romper: HoldingEnemy {
    var blood: BloodSource { .romper }
    var facing: Int { state.yaw }
    var collidable: Bool { solid }
    var lowAimPriority: Bool { health.down }
    var hasDetectedPlayer: Bool { state.detected }
    var leaping: Bool { state.locked }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 204 * 16, floor: floor) }
    var figure: EnemyFigure? { EnemyFigure(model: assets.model, pose: pose.characterPose) }

    // JACK never reads the push of a hit.
    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12)
    }

    mutating func stop() {
        state.speed = 0
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let cylinder: ActorCylinder =
            harry.pin.map { .harry(turn.player.position, pinned: $0.body) }
            ?? .harry(turn.player.position, box: turn.box)
        let view = RomperView(turn, canLeap: turn.mayLeap && !harry.dead)
        let origin = position
        let result = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(
                view, harry: cylinder, held: harry.held, collision: turn.collision, others: turn.obstacles,
                slotsBefore: turn.slotsBefore, targeted: turn.targeted, random: &random, spill: spill)
        }
        if let cue = result.cue { field.play(.cue(cue), at: origin, volume: 128) }
        deliver(result, turn: turn, harry: &harry, field: &field)
        return nil
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        let point = position, listener = field.listener
        audio(delta: turn.step.delta, random: &field.random) { sample, volume, pitch in
            field.sounds.append(listener.sound(sample, at: point, volume: volume, pitch: pitch))
        }
    }

    /// The catch and each pulse of the drain wait for Harry's next update.
    private func deliver(
        _ result: Result, turn: EnemyTurn, harry: inout PlayerInjury, field: inout CombatField
    ) {
        if result.contact != nil {
            // Attack 54 does no damage, but Combat_HitApply still draws for it.
            _ = field.random.damageQ12(RomperGrab.attack.damage)
            harry.grab(from: turn.slot)
        }

        guard let drain = result.drain else { return }

        harry.contact(drain.damage, from: turn.slot, sound: .wound, attack: RomperDrain.attack)
        field.bleed(
            at: CombatSpace.world(drain.point), size: RomperDrain.blood, owner: -1, blood: .romper,
            anchor: turn.player.bloodAnchor, on: turn.collision)
    }
}

private extension RomperView {
    init(_ turn: EnemyTurn, canLeap: Bool) {
        let player = turn.player
        let point = CombatSpace.native(player.position)
        self.init(
            player: RomperTarget(
                point: point, yaw: GroanerMovement.units(player.yaw),
                heading: GroanerMovement.units(player.travelHeading), speed: GroanerMovement.q(player.speed),
                floor: turn.collision.streetSurface([point.x, point.z]).height),
            noise: turn.frame.noise, difficulty: turn.frame.difficulty, canLeap: canLeap, step: turn.step)
    }
}
