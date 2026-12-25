import SH1Assets

/// The boss of the roof of the shopping center, Floatstinger_Update.
///
/// A moth that flies around Harry. It stings him with its tail when it is close and spits acid at him from afar. After
/// many hits it is angry for a while, which makes it fast and lets it spit three streams at once.
struct Floatstinger: Sendable {
    typealias Vector = SIMD3<Int>

    /// Combat_AttackPerform with row 59. One sting hits once.
    static let sting = MeleeSweep.Attack(
        59, 0...99, damage: 18, blood: 4, shock: 0, range: 0...819, size: [819, 819, 0])
    /// Floatstinger_Init, where it waits: 114.5 m west, 2 m under the zero of the map, 108 m north, looking west.
    private static let start = SIMD3(-468_992, 8192, 442_368), startYaw = -1024
    /// Where func_800D6800 holds it, and its way.
    private static let end = SIMD3(-491_520, 8192, 442_368), endYaw = 2048

    let assets: FloatstingerAssets
    private let roof: FloatstingerRoof
    private(set) var control: FloatstingerControl
    private(set) var pose: EnemyPose
    private(set) var hull = FloatstingerHull()
    private var sweep = MeleeSweep()
    /// What the hits since the last update did.
    private var damage = 0

    var positionQ12: Vector { control.flight.position }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }

    init(difficulty: CombatDifficulty, assets: FloatstingerAssets) {
        self.assets = assets
        roof = FloatstingerRoof(blocks: assets.blocks)
        control = FloatstingerControl(at: Self.start, yaw: Self.startYaw, difficulty: difficulty, assets: assets)
        pose = Self.pose(control, assets: assets)
    }

    /// The second half of func_800D37E8.
    private static func pose(_ control: FloatstingerControl, assets: FloatstingerAssets) -> EnemyPose {
        let turns = zip(assets.bends, control.flinch.angles).filter { $1 != 0 }.map { bend, angle in
            switch bend.axis {
            case .x: EnemyPose.Turn(joint: bend.joint, pitch: angle)
            case .y: EnemyPose.Turn(joint: bend.joint, yaw: angle, axes: .joint)
            case .z: EnemyPose.Turn(joint: bend.joint, roll: angle)
            }
        }
        return EnemyPose(
            model: assets.model, sample: control.playback.sample, position: control.flight.position,
            yaw: control.flight.yaw, turns: turns)
    }

    mutating func hit(_ amount: Int) { damage += amount }

    /// The scene of its death holds it where the camera looks.
    mutating func stage() { control.flight.stage(at: Self.end, yaw: Self.endYaw) }

    /// EventFlag_351. The scene of its death lets it fall.
    mutating func fall() { control.mayFall = true }

    // MARK: - Update order

    /// - Parameters:
    ///   - target: Harry's inner volume. Nil if nothing can hit him.
    ///   - collision: What is between him and the sting.
    /// - Returns: What the sting hits. The rest is in ``FloatstingerControl/events``.
    mutating func advance(
        _ view: FloatstingerView, target: BodyVolume?, collision: TownCollision, random: inout CombatRandom
    ) -> MeleeSweep.Impact? {
        control.take(damage, isHarryDead: view.harry.isDead, step: view.step)
        damage = 0

        if !control.isStinging { sweep = MeleeSweep() }
        let impact = view.poll && control.strikes ? target.flatMap { strike($0, collision: collision) } : nil
        let mouth = pose.joint(assets.mouth.joint, point: assets.mouth.point)
        control.act(view, body: .init(mouth: mouth, lowest: hull.floor), roof: roof, random: &random)
        move(view)
        control.animate(view.step, tracks: assets.tracks)

        pose = Self.pose(control, assets: assets)
        hull.fit(
            pose, sockets: assets.hull, at: positionQ12, harry: view.harry,
            stingTime: control.isStinging ? control.playback.time : nil)
        return impact
    }

    /// The sting where the last pose left it.
    private mutating func strike(_ harry: BodyVolume, collision: TownCollision) -> MeleeSweep.Impact? {
        let points = assets.sting.map { pose.joint($0.joint, point: $0.point) }, way = points[1] &- points[0]
        let angles = CombatAngles(
            yaw: CombatAngles.angle(way.x, way.z),
            pitch: CombatAngles.angle(FloatstingerFlight.length(way.x, way.z), way.y))
        let playback = control.playback
        return sweep.strike(
            Self.sting, offset: playback.frame - assets.tracks[playback.motion].keys.lowerBound, origin: points[0],
            angles: angles, eye: CombatSpace.world(positionQ12 &+ [0, hull.top, 0]), target: harry,
            collision: collision)
    }

    /// func_800D35F0
    private mutating func move(_ view: FloatstingerView) {
        let flight = control.flight, delta = view.step.delta
        let stride = EnemyStride.offset(speed: flight.speed, delta: delta, along: flight.heading)
        let way = view.move(
            hull.cylinder(at: positionQ12), positionQ12, [stride.x, (flight.fallSpeed * delta) >> 12, stride.y])
        control.flight.position &+= [way.x, 0, way.z]

        // The roof pushes it out, and it does not sink into the roof.
        let push = roof.push(positionQ12, lowest: hull.floor, yaw: flight.yaw) ?? .zero
        let rest = view.move(hull.cylinder(at: positionQ12), positionQ12, [push.x, 0, push.y])
        control.flight.position &+= [rest.x, 0, rest.z]
        if roof.push(positionQ12 &+ [0, way.y, 0], lowest: hull.floor, yaw: flight.yaw) == nil {
            control.flight.position.y += way.y
        }
    }
}
