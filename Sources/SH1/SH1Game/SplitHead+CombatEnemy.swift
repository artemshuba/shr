import SHCore
import SH1Assets

extension SplitHead: CombatEnemy {
    /// CHARA_FILE_INFOS row 14, -0.7 m in Q8.
    private static let cameraLift = 179 * 16
    /// sharedFunc_800D2E8C plays its sounds at an eighth of the full volume.
    private static let cryVolume = 32
    /// The noise of a cry, as after any other hit.
    private static let cryNoise: UInt8 = 64
    /// The snap of the jaws is as loud as a sound gets.
    private static let killVolume = 255
    /// The blood of a bite comes from this box around Harry, Q12 metres. It starts a metre above his feet.
    private static let chewWidth = 1024, chewHeight = 2048, chewBase = 4096
    private static let chewSize = 2

    var blood: BloodSource? { .splitHead }
    var facing: Int { control.yaw }
    var healthQ12: Int { health << 12 }
    /// Its outline keeps Harry away instead of a cylinder. Shots and traces still find the body.
    var isSolid: Bool { false }
    var lowAimPriority: Bool { false }
    /// SplitHead_Init sets CharaFlag_Hit.
    var hasDetectedPlayer: Bool { true }
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var figure: EnemyFigure? {
        EnemyFigure(model: assets.model, pose: assets.characterPose(pose, isOpen: control.isOpen))
    }
    var musicBoss: MusicScene.Boss? {
        MusicScene.Boss(health: health, height: positionQ12.y, isOpen: hasOpened)
    }

    var body: BodyVolume {
        let center = CombatSpace.world([
            positionQ12.x + target.offset.x, target.middle, positionQ12.z + target.offset.y,
        ])
        return BodyVolume(
            center: center, bottom: -GroanerMovement.metres(target.bottom), top: -GroanerMovement.metres(target.top),
            radius: GroanerMovement.metres(target.radius), baseY: position.y)
    }

    /// sharedFunc_800D3B30 leaves it without an outer radius.
    var cylinder: ActorCylinder {
        ActorCylinder(
            point: [position.x, position.z], bottom: position.y, top: -GroanerMovement.metres(target.top), radius: 0,
            inner: body, priority: .high)
    }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, attack: damage.attack)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        guard !isWaiting else { return nil }

        let player = turn.player, obstacle = turn.harry(harry)
        let trace = PursuitTrace(
            origin: position, collision: turn.collision, actors: turn.obstacles, player: obstacle)
        let view = SplitHeadView(
            step: turn.step, player: CombatSpace.native(player.position), difficulty: turn.frame.difficulty)
        let surroundings = Surroundings(
            collision: turn.collision, obstacles: turn.obstacles + [obstacle], recoil: harry.shove.recoil,
            isHarryDead: harry.dead, isClear: { !trace.wall(yaw: $0, distance: $1) })
        let result = advance(view, in: surroundings, random: &field.random)
        harry.shove.recoil = .zero

        for cry in result.cries { perform(cry, turn: turn, field: &field) }
        let cries = harry.press(
            result.force, offset: result.shove, yaw: GroanerMovement.units(player.yaw),
            changingGait: player.changingGait, isBossAlive: health > 0)
        for cue in cries {
            field.play(.cue(cue), at: player.position, volume: Self.cryVolume)
            if cue == .bite { field.noise = Self.cryNoise }
        }
        if result.kills {
            harry.swallow()
            field.play(.cue(.splitKill), at: player.position, volume: Self.killVolume)
        }
        return nil
    }

    private func perform(_ cry: SplitHeadCry, turn: EnemyTurn, field: inout CombatField) {
        let harry = turn.player.position
        switch cry {
        case .cue(let cue): field.play(.cue(cue), at: position, volume: 128)
        case .roar(let volume): field.loop(.splitRoar, at: position, volume: volume, player: harry)
        case .hush: field.stopLoop(.splitRoar)
        case .chew:
            var point = CombatSpace.native(harry)
            point.x -= field.random.rand16(.blood) % Self.chewWidth + 1
            point.y -= field.random.rand16(.blood) % Self.chewHeight + Self.chewBase
            point.z -= field.random.rand16(.blood) % Self.chewWidth + 1
            field.bleed(
                at: CombatSpace.world(point), size: Self.chewSize, owner: -1, blood: .splitHead,
                anchor: turn.player.bloodAnchor, on: turn.collision)
        }
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        if let drop = drip(turn.step, random: &field.random) {
            field.effects.drip(drop, random: &field.random)
        }
        field.effects.strands = strands(turn.step)

        let sounds = sing(turn.step, random: &field.random)
        for step in sounds.steps {
            let way = GroanerMovement.offset(SplitHeadVoice.Step.distance, along: step.yaw)
            field.play(
                .cue(.splitStep), at: CombatSpace.world(positionQ12 &+ [way.x, 0, way.y]), volume: step.volume,
                pitch: step.pitch)
        }
        if let cue = sounds.voice { field.play(.cue(cue), at: position, volume: 128) }
    }
}
