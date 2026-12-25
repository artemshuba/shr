import SHCore
import SH1Assets
import simd

extension MonsterCybil: HoldingEnemy {
    /// CHARA_FILE_INFOS row 24, 1.35 m in Q8: the camera looks at her chest.
    private static let cameraLift = 345 * 16
    /// Where the muzzle is from her right hand, native Q8. func_8006342C
    private static let muzzle = SIMD3(2, -13, 67)
    private static let stepVolume = 128
    /// Her shot draws as much blood as a heavy blow.
    private static let shotBlood = 3
    /// Sfx_HarryFallGasp when he stumbles.
    private static let gaspVolume = 32

    var blood: BloodSource? { .monsterCybil }
    var facing: Int { control.yaw }
    var healthQ12: Int { control.health }
    var isAlive: Bool { control.health > 0 }
    var lowAimPriority: Bool { false }
    /// MonsterCybil_Init sets CharaFlag_Hit and CharaFlag_NoRadioStatic.
    var hasDetectedPlayer: Bool { true }
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var musicBoss: MusicScene.Boss? { MusicScene.Boss(health: healthQ12, height: positionQ12.y) }
    var figure: EnemyFigure? {
        EnemyFigure(model: assets.model, pose: assets.characterPose(pose, isArmed: control.isArmed))
    }

    mutating func take(_ damage: EnemyDamage) { hit(damage.amountQ12) }

    func captor(of harry: PlayerPin.Placement) -> PlayerPin.Captor {
        PlayerPin.Captor(point: [positionQ12.x, positionQ12.z], yaw: control.yaw)
    }

    /// She sees for herself that he has got away.
    mutating func stop() {}

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        advance(view(turn, of: harry, camera: field.listener.camera), random: &field.random)
        for event in events { perform(event, turn: turn, harry: &harry, field: &field) }
        if ride.speed != 0 { hum(turn, field: &field) }
        field.effects.follow(muzzlePoint, owner: turn.slot)
        harry.isImmune = control.health <= 0
        return nil
    }

    // MARK: - What she sees

    private func view(_ turn: EnemyTurn, of harry: PlayerInjury, camera: CameraPose) -> MonsterCybilView {
        let collision = turn.collision, target = turn.harry(harry), actors = turn.obstacles + [target]
        // The inner volume of a dead Harry has no radius, unless he has died on the floor.
        let shape = harry.dead && harry.thrown == nil ? nil : target.inner
        return MonsterCybilView(
            step: turn.step, harry: Self.harry(turn, harry), isDark: turn.frame.light == .dark,
            isAimedAt: turn.frame.target == turn.slot,
            isOnScreen: { PALCamera.shows($0, $1, from: camera) },
            move: { collision.combatMove($0, at: CombatSpace.world($1), offset: $2, actors: actors).offset },
            trace: { Self.trace(from: $0, along: $1, in: collision, harry: shape) },
            isBlocked: { Self.trace(from: $0, along: $1, in: collision, harry: nil) != nil },
            strike: { attack, hand, yaw, eyes in
                guard let inner = target.inner else { return nil }

                var sweep = MeleeSweep()
                return sweep.strike(
                    attack, offset: attack.window.lowerBound, origin: hand, angles: CombatAngles(yaw: yaw, pitch: 1024),
                    eye: CombatSpace.world(eyes), target: inner, collision: collision)
            })
    }

    private static func harry(_ turn: EnemyTurn, _ harry: PlayerInjury) -> MonsterCybilView.Harry {
        let fall: MonsterCybilView.Harry.Fall? =
            switch harry.thrown?.stage {
            case .flies: .flies
            case .lies: .lies
            case .rises: .rises
            case nil: nil
            }
        let grip = harry.pin.flatMap { pin -> MonsterCybilView.Harry.Grip? in
            guard pin.hold == .neck else { return nil }

            let playback = pin.playback
            return .init(
                side: pin.stage == .held ? pin.side : nil,
                time: playback.clip.keys.lowerBound << 12 + playback.time)
        }
        return MonsterCybilView.Harry(
            position: CombatSpace.native(turn.player.position),
            middle: harry.thrown?.body.middle ?? PlayerThrow.Body.standing.middle, speed: turn.player.motor?.speed ?? 0,
            isStruck: harry.struck, isProtected: !turn.vulnerable, isDead: harry.dead, fall: fall, grip: grip)
    }

    private static func trace(
        from point: Vector, along way: Vector, in collision: TownCollision, harry: BodyVolume?
    ) -> MonsterCybilView.Obstacle? {
        guard var ray = CombatRay(from: CombatSpace.world(point), along: CombatSpace.world(way)) else { return nil }

        collision.traceStreet(&ray)
        if let harry { ray.test(harry, index: 0) }
        return ray.hit.map { hit in
            if case .actor = hit.object { .harry(at: CombatSpace.native(hit.point)) } else { .wall }
        }
    }

    // MARK: - What she does

    private var muzzlePoint: SIMD3<Float> { CombatSpace.world(pose.joint(Self.hand, point: Self.muzzle)) }

    private func perform(
        _ event: MonsterCybilEvent, turn: EnemyTurn, harry: inout PlayerInjury, field: inout CombatField
    ) {
        switch event {
        case .play(let cue, let point, let volume): field.play(.cue(cue), at: CombatSpace.world(point), volume: volume)
        case .step(let point, let pitch):
            field.play(.cue(.metal), at: CombatSpace.world(point), volume: Self.stepVolume, pitch: pitch)
        case .turns(true): break
        case .turns(false): field.stopLoop(.carousel)
        case .trip:
            harry.trip()
            field.play(.cue(.gasp), at: turn.player.position, volume: Self.gaspVolume)
        case .flash(let pitch, let yaw):
            field.effects.shoot(
                at: muzzlePoint, yaw: yaw, pitch: pitch, weapon: .handgun, owner: turn.slot, random: &field.random)
        case .hit(let blow): land(blow, turn: turn, harry: &harry, field: &field)
        case .shove: harry.jar()
        case .drain(let amount): harry.drain(amount)
        }
    }

    /// Combat_HitApply
    private func land(
        _ blow: MonsterCybilEvent.Blow, turn: EnemyTurn, harry: inout PlayerInjury, field: inout CombatField
    ) {
        guard blow.attack != MonsterCybilControl.grab else { return harry.grab(from: turn.slot, .neck) }

        let sound: CombatCue =
            switch blow.attack {
            case MonsterCybilControl.shot: .burn
            case MonsterCybilControl.pistolBlow: .bite
            default: .wound
            }
        harry.contact(blow.damage, from: turn.slot, sound: sound, attack: blow.attack.rawValue, push: blow.push)
        if blow.attack == MonsterCybilControl.shot {
            let point = CombatSpace.world(blow.point)
            field.bleed(
                at: point, size: Self.shotBlood, owner: -1, blood: .harry, anchor: turn.player.bloodAnchor,
                bullet: Wounds.Bullet(weapon: .handgun, way: simd_normalize(point - muzzlePoint)), on: turn.collision)
        }
    }

    /// The merry-go-round sounds as loud and as high as it is fast.
    private func hum(_ turn: EnemyTurn, field: inout CombatField) {
        field.loop(
            .carousel, at: CombatSpace.world(MerryGoRound.motor), volume: ride.hum, pitch: ride.hum,
            player: turn.player.position)
    }
}
