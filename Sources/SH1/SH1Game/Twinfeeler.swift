import SH1Assets

/// The boss of the hall under the mall, Twinfeeler_Update.
///
/// A larva that swims under the floor. It comes up near Harry, throws acid if he is in front of it, crawls to the edge of
/// the soft floor and sinks again. Nothing can hit it down there.
struct Twinfeeler: Sendable {
    typealias Vector = SIMD3<Int>

    /// Everything around it that one update reads.
    struct Surroundings {
        let collision: TownCollision
        /// The other bodies and Harry.
        let obstacles: [ActorCylinder]
    }

    /// What it does to Harry while it comes up. Requested again on every update.
    static let headButt = MeleeSweep.Attack(
        61, 0...99, damage: 10, blood: 0, shock: 7168, range: 1638...1638, size: [2457, 2457, 2457])
    /// How much of a blow moves it, 3.5 in Q12.
    private static let recoil = 14336
    /// How far under Harry it starts, 10 m.
    private static let depth = 40960

    let assets: TwinfeelerAssets
    private(set) var control: TwinfeelerControl
    private(set) var pose: EnemyPose
    private(set) var hull = TwinfeelerHull()
    private(set) var ground: TwinfeelerGround
    private var sweep = MeleeSweep()
    /// The key of the last update. An earlier one means that the motion has started again.
    private var sweepKey = 0
    /// What the hits since the last update did, and where they shove it. Q12
    private var damage = 0, blow = Vector.zero
    /// twinfeelerProps.damage.position, which is left of the last shove.
    private var push = Vector.zero
    private var fallSpeed = 0

    var positionQ12: Vector { control.position }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }

    /// It waits under Harry, wherever he starts.
    ///
    /// - Parameter ground: What the scene before the fight has left on the floor.
    init(before player: Vector, assets: TwinfeelerAssets, ground: TwinfeelerGround = TwinfeelerGround()) {
        self.assets = assets
        self.ground = ground
        control = TwinfeelerControl(at: player &+ [0, Self.depth, 0], yaw: 0, assets: assets)
        pose = Self.pose(control, assets: assets)
    }

    private static func pose(_ control: TwinfeelerControl, assets: TwinfeelerAssets) -> EnemyPose {
        EnemyPose(
            model: assets.model, sample: control.playback.sample, position: control.position, yaw: control.yaw)
    }

    mutating func hit(_ amount: Int, impulse: Vector) {
        damage += amount
        blow &+= impulse
    }

    // MARK: - Update order

    /// - Returns: What it asks for.
    mutating func advance(
        _ view: TwinfeelerView, in scene: Surroundings, random: inout CombatRandom
    ) -> [TwinfeelerEvent] {
        takeHit(isHarryDead: view.harry.isDead)
        let head = pose.joint(TwinfeelerAssets.head)
        control.act(view, head: head, assets: assets, random: &random)
        move(view.step, in: scene)
        control.begin(view, head: head, assets: assets, random: &random)

        control.playback.advance(delta: view.step.delta, tracks: assets.tracks)
        pose = Self.pose(control, assets: assets)
        hull.fit(
            pose, at: positionQ12, sinks: control.playback.motion == .burrow && control.playback.active,
            bodies: assets.bodies, poll: view.poll)
        rearm()

        return control.events
    }

    /// func_800D3E58
    private mutating func takeHit(isHarryDead: Bool) {
        defer {
            damage = 0
            blow = .zero
        }
        guard damage > 0, control.health >= 0 else { return }

        push = blow
        control.take(damage, isHarryDead: isHarryDead, assets: assets)
    }

    /// func_800D55C8
    private mutating func move(_ step: CombatStep, in scene: Surroundings) {
        let shove = (push &* Self.recoil) &>> 12, way = GroanerMovement.offset(control.speed, along: control.yaw)
        let x = shove.x + way.x, z = shove.z + way.y
        let speed = CombatRoot.q12(((x * x) >> 12) + ((z * z) >> 12))
        fallSpeed += step.gravityQ12

        if !control.isUnderground {
            let stride = EnemyStride.offset(speed: speed, delta: step.delta, along: CombatAngles.angle(x, z))
            let move = scene.collision.combatMove(
                hull.cylinder(at: positionQ12), at: position,
                offset: [stride.x, (fallSpeed * step.delta) >> 12, stride.y], actors: scene.obstacles)
            control.position &+= move.offset
            if control.position.y > move.height {
                control.position.y = move.height
                fallSpeed = 0
            }
        }

        if step.control > 0 { push = SIMD3(Self.settle(push.x), Self.settle(push.y), Self.settle(push.z)) }
        control.yaw = GroanerMovement.signed(control.yaw)
    }

    /// Half of a shove is left after a PAL frame.
    private static func settle(_ push: Int) -> Int {
        let rest = CombatRoot.q12(((push * push) >> 12) >> 2)
        return push > 0 ? rest : -rest
    }

    // MARK: - Contact

    /// A link between two motions ends the attack, so the next motion can hit again.
    private mutating func rearm() {
        let playback = control.playback
        if !playback.active || playback.frame < sweepKey { sweep = MeleeSweep() }
        sweepKey = playback.active ? playback.frame : 0
    }

    /// func_800D54B4. The head rams whatever is in its way while it comes up, once.
    mutating func ram(_ harry: BodyVolume, collision: TownCollision) -> MeleeSweep.Impact? {
        let playback = control.playback
        guard control.state == .rise || control.state == .spit, playback.active else { return nil }

        let head = pose.joint(TwinfeelerAssets.head)
        return sweep.strike(
            Self.headButt, offset: playback.frame - assets.tracks[playback.motion].keys.lowerBound, origin: head,
            angles: CombatAngles(yaw: control.yaw, pitch: 1024),
            eye: CombatSpace.world([positionQ12.x, positionQ12.y + hull.top, positionQ12.z]), target: harry,
            collision: collision)
    }

    // MARK: - Ground

    /// The dust and the marks on the floor. They change once per PAL frame, after the blow.
    mutating func dig(_ view: TwinfeelerView, random: inout CombatRandom) {
        for hole in control.digs { ground.start(hole, floor: view.floor([hole.point.x, hole.point.z])) }
        guard view.poll else { return }

        ground.advance(
            view.step.control, joint: pose.joint, yaw: control.yaw, isUnderground: control.isUnderground,
            assets: assets, random: &random)
    }
}
