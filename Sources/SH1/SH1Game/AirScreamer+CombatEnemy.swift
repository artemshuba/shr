import SHCore
import SH1Assets

extension AirScreamer: CombatEnemy {
    var blood: BloodSource? { .air }
    var finishRadius: Int { 4915 }
    var facing: Int { yaw }
    // The outdoor BIRD never reads or writes the shared leap flag.
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 153 * 16) }
    var figure: EnemyFigure? { EnemyFigure(model: model, pose: pose.characterPose) }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, attack: damage.attack, impulse: damage.impulse)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        // This kind plays the previous update's sounds before it moves.
        if healthQ12 >= 0 && !isMuted {
            let point = position
            voice.emit(species == .airScreamer ? frames.sounds : frames.nightSounds, health: healthQ12) {
                sample, volume in
                field.play(sample, at: point, volume: volume)
            }
        }

        let view = view(turn)
        let contact = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(view, delta: turn.step.delta, random: &random, spill: spill)
        }
        if callsHelp {
            pack.callHelp(for: turn.slot)
            callsHelp = false
        }
        guard let contact, let point = contact.hit.contacts.first?.point else { return nil }

        return EnemyStrike(attack: contact.kind.attack, point: point, sound: contact.kind == .scratch ? .bite : .beak)
    }

    private func view(_ turn: EnemyTurn) -> AirField {
        var view = AirField(turn.player, collision: turn.collision, assets: assets, difficulty: turn.frame.difficulty)
        view.others = turn.obstacles
        view.aiming = turn.frame.aiming
        view.aimTime = turn.frame.aimTime
        view.targeted = turn.targeted
        view.canAttack = turn.vulnerable
        view.noise = turn.frame.noise
        view.box = turn.box
        view.light = turn.frame.light
        return view
    }
}

extension AirField {
    init(_ player: TownPlayer, collision: TownCollision, assets: CombatAssets, difficulty: CombatDifficulty) {
        let p = CombatSpace.native(player.position)
        self.init(
            player: p, yaw: GroanerMovement.units(player.yaw), heading: GroanerMovement.units(player.travelHeading),
            speed: GroanerMovement.q(player.speed), difficulty: difficulty, collision: collision,
            ceilings: AirCeilings(collision.ceilings, around: p))
    }
}
