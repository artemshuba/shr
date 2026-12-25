import SHCore
import SH1Assets
import simd

extension Floatstinger: CombatEnemy {
    /// CHARA_FILE_INFOS row 15, 2.3 m in Q8: the camera looks under the moth.
    private static let cameraLift = 588 * 16

    var blood: BloodSource? { .floatstinger }
    var facing: Int { control.flight.yaw }
    var healthQ12: Int { control.health }
    var isAlive: Bool { control.health > 0 }
    var body: BodyVolume { hull.body(at: positionQ12) }
    var cylinder: ActorCylinder { hull.cylinder(at: positionQ12) }
    var lowAimPriority: Bool { false }
    /// Floatstinger_Init sets CharaFlag_Hit.
    var hasDetectedPlayer: Bool { true }
    /// The same line sets CharaFlag_NoRadioStatic.
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var musicBoss: MusicScene.Boss? { MusicScene.Boss(health: healthQ12, height: positionQ12.y) }
    var figure: EnemyFigure? { EnemyFigure(model: assets.model, pose: pose.characterPose) }

    mutating func take(_ damage: EnemyDamage) { hit(damage.amountQ12) }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let isHarryDead = harry.dead, target = isHarryDead ? nil : turn.harry(harry).inner
        let actors = turn.obstacles + [turn.harry(harry)], collision = turn.collision
        let view = FloatstingerView(
            step: turn.step,
            harry: FloatstingerView.Harry(
                position: CombatSpace.native(turn.player.position), box: turn.box, isVulnerable: turn.vulnerable,
                isDead: isHarryDead),
            difficulty: turn.frame.difficulty,
            move: { collision.combatMove($0, at: CombatSpace.world($1), offset: $2, actors: actors).offset },
            isBlocked: { Self.isBlocked(from: $0, along: $1, in: collision, by: actors) })
        let impact = advance(view, target: target, collision: collision, random: &field.random)
        for event in control.events { perform(event, turn: turn, field: &field) }
        harry.isImmune = control.health == 0

        return impact?.contacts.first.map { EnemyStrike(attack: Self.sting, point: $0.point, sound: .bite) }
    }

    /// Ray_GeomAndCharaTraceGet
    private static func isBlocked(
        from point: Vector, along way: Vector, in collision: TownCollision, by actors: [ActorCylinder]
    ) -> Bool {
        guard var ray = CombatRay(from: CombatSpace.world(point), along: CombatSpace.world(way)) else { return false }

        collision.traceStreet(&ray)
        for (index, actor) in actors.enumerated() { ray.test(actor.inner ?? actor.outer, index: index) }
        return ray.hit != nil
    }

    private func perform(_ event: FloatstingerEvent, turn: EnemyTurn, field: inout CombatField) {
        switch event {
        case .play(let cue, let point, let volume):
            field.play(.cue(cue), at: CombatSpace.world(point), volume: volume)
        case .spit(let start, let end):
            field.effects.throwAcid(
                .floatstinger, from: start, to: end, owner: turn.slot, difficulty: turn.frame.difficulty)
        }
    }
}
