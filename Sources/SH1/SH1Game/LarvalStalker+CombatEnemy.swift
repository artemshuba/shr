import SHCore
import SH1Assets

extension LarvalStalker: CombatEnemy {
    /// CHARA_FILE_INFOS row 6, -0.5 m in Q8.
    private static let cameraLift = 128 * 16
    /// Q8 0.5
    private static let volume = 128

    /// The type that its unused death would bleed with.
    var blood: BloodSource? { .mumbler }
    var facing: Int { control.yaw }
    var body: BodyVolume { BodyVolume(position: position, yaw: shapeYaw, shape: shape) }
    var cylinder: ActorCylinder { ActorCylinder(position: position, yaw: shapeYaw, shape: shape) }
    var collidable: Bool { false }
    var lowAimPriority: Bool { false }
    var hasDetectedPlayer: Bool { false }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var figure: EnemyFigure? {
        healthQ12 < 0 ? nil : EnemyFigure(model: assets.model, pose: pose.characterPose, fade: fade)
    }

    /// Nothing can hit it.
    mutating func take(_ damage: EnemyDamage) {}

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let player = turn.harry(harry), light = turn.frame.light
        let view = LarvalStalkerView(
            point: CombatSpace.native(turn.player.position), pace: GroanerMovement.q(turn.player.speed),
            radius: GroanerMovement.q(player.radius), light: light, held: pack.grabbed, step: turn.step)
        let trace = PursuitTrace(origin: position, collision: turn.collision, actors: [])
        let harry = CombatSpace.world(view.point), aim = shape.aim, cylinder = cylinder, origin = position
        let scene = Surroundings(
            probe: trace, hidden: { trace.sightBlocked(to: harry, eyeHeight: aim, light: light) },
            move: { turn.collision.combatMove(cylinder, at: origin, offset: $0, actors: []) })

        if let point = advance(view, in: scene, random: &field.random) {
            field.play(.cue(.larvalFright), at: CombatSpace.world(point), volume: Self.volume)
        }
        return nil
    }
}
