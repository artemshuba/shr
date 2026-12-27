import SHCore
import SH1Assets
import simd

extension Twinfeeler: CombatEnemy {
    /// CHARA_FILE_INFOS row 20, -0.7 m in Q8.
    private static let cameraLift = 179 * 16
    /// func_800D3AE0 plays every sound at the full volume.
    private static let volume = 255
    /// func_8006DC18 looks a metre ahead and past posts thinner than 0.3 m, Q12 and Q8.
    private static let wallReach = 4096, leastPost = 76

    var blood: BloodSource? { .twinfeeler }
    var facing: Int { control.yaw }
    var healthQ12: Int { control.health }
    /// Under the floor nothing can hit it, but it is still there.
    var isAlive: Bool { !control.isDying }
    /// func_8006CC9C asks for no health, so it is in the way under the floor and dead as well.
    var isSolid: Bool { true }
    var limbs: [ActorCylinder] { hull.limbs }
    var body: BodyVolume { hull.body(at: positionQ12) }
    var cylinder: ActorCylinder { hull.cylinder(at: positionQ12) }
    /// CharaFlag_Unk2
    var lowAimPriority: Bool { control.isDying }
    /// Twinfeeler_Init sets CharaFlag_Hit.
    var hasDetectedPlayer: Bool { true }
    /// Twinfeeler_Init sets CharaFlag_NoRadioStatic.
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var musicBoss: MusicScene.Boss? { MusicScene.Boss(health: healthQ12, height: positionQ12.y) }
    var figure: EnemyFigure? {
        guard control.state != .gone else { return nil }

        return EnemyFigure(model: assets.model, pose: assets.characterPose(pose, key: control.playback.frame))
    }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, impulse: CombatSpace.native(damage.impulse))
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let view = view(turn, isHarryDead: harry.dead), wasCrawling = control.state == .crawl
        let surroundings = Surroundings(
            collision: turn.collision, obstacles: turn.obstacles + [turn.harry(harry)])
        let events = advance(view, in: surroundings, random: &field.random)
        for event in events { perform(event, turn: turn, field: &field) }
        // The original stops this sound on every update of another state.
        if wasCrawling && control.state != .crawl { play(.stop(.feelerCrawl), volume: 0, field: &field) }
        harry.isImmune = control.isDying

        // The original tests the blow once per displayed frame. SHR does it on the PAL poll like all others.
        guard view.poll, !harry.dead, let target = turn.harry(harry).inner,
            let impact = ram(target, collision: turn.collision), let contact = impact.contacts.first
        else { return nil }

        return EnemyStrike(
            attack: Self.headButt, point: contact.point, sound: .beak, push: CombatSpace.native(impact.impulse))
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        dig(view(turn, isHarryDead: false), random: &field.random)
        field.effects.ground = ground
    }

    private func view(_ turn: EnemyTurn, isHarryDead: Bool) -> TwinfeelerView {
        let player = turn.player, yaw = GroanerMovement.units(player.yaw), collision = turn.collision
        return TwinfeelerView(
            step: turn.step,
            harry: TwinfeelerView.Harry(
                position: CombatSpace.native(player.position), yaw: yaw, speed: player.motor?.speed ?? 0,
                heading: player.motor?.heading ?? yaw, isDead: isHarryDead),
            floor: { collision.bloodSurface($0).height },
            wall: { Self.wall(from: $0, yaw: $1, in: collision) })
    }

    /// func_8006DC18, the way to a wall in native Q12 metres. It sees no one.
    private static func wall(from point: SIMD3<Int>, yaw: Int, in collision: TownCollision) -> Int? {
        let way = GroanerMovement.offset(wallReach, along: yaw)
        guard var ray = CombatRay(from: CombatSpace.world(point), along: CombatSpace.world([way.x, 0, way.y])) else {
            return nil
        }

        collision.traceStreet(&ray, ignoringFloors: true, leastPost: leastPost)
        return ray.hit.map { $0.distance << 4 }
    }

    private func perform(_ event: TwinfeelerEvent, turn: EnemyTurn, field: inout CombatField) {
        switch event {
        case .play(let cue): play(.cue(cue), volume: Self.volume, field: &field)
        case .stop(let cue): play(.stop(cue), volume: 0, field: &field)
        case .spit(let start, let end):
            field.effects.throwAcid(
                .twinfeeler, from: start, to: end, owner: turn.slot, difficulty: turn.frame.difficulty)
        }
    }

    private func play(_ sample: CombatSound.Sample, volume: Int, field: inout CombatField) {
        field.play(sample, at: position, volume: volume)
    }
}
