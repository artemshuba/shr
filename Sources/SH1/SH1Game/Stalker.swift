import SHCore
import SH1Assets

/// A Stalker, or a Mumbler if its assets come from one of their maps. The order
/// is that of Stalker_Update: damage, control, movement, playback with its
/// swipe, the hull that the next update reads, and the voice.
struct Stalker: Sendable {
    typealias Vector = SIMD3<Int>

    /// Everything around it that one update reads.
    struct Surroundings {
        let harry: ActorCylinder
        let collision: TownCollision
        let others: [ActorCylinder]
        let camera: CameraPose
        /// Harry aims at it or finishes it. A dead body waits for him.
        let targeted: Bool
    }

    struct Result {
        var grip: StalkerControl.Grip?
        var strike: EnemyStrike?
    }

    /// The box that the camera has to miss before it turns at once. The source
    /// puts both ends along Z at -1 m, so it is flat. Q12.
    private static let screenBox = (low: Vector(-4096, -7372, -4096), high: Vector(4096, 0, -4096))

    /// 03HEAD
    private static let head = 3

    let assets: StalkerAssets
    let difficulty: CombatDifficulty
    var state: StalkerControl
    private(set) var pose: EnemyPose
    private(set) var positionQ12: Vector
    private(set) var health: StalkerHealth
    /// CharaFlag_Hit. It has known of Harry at least once.
    private(set) var detected = false
    /// Height of the point that both attacks start from. Q12, native Y.
    private(set) var reach = 0
    private var swipe = StalkerSwipe()
    private var voice: StalkerVoice
    private var shape: EnemyShape
    /// The yaw that the offsets of `shape` were turned by.
    private var shapeYaw: Int

    /// The map lets the body go whether or not Harry still aims at it.
    var healthQ12: Int { health.gone ? -1 : health.amount }
    /// CharaCollisionState_Ignore starts when Harry gives up the body.
    var solid: Bool { healthQ12 >= 0 }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var cylinder: ActorCylinder { ActorCylinder(position: position, yaw: shapeYaw, shape: shape) }
    var body: BodyVolume { BodyVolume(position: position, yaw: shapeYaw, shape: shape) }
    private var eye: SIMD3<Float> { position + [0, shape.top, 0] }

    init(
        at p: Vector, yaw: Int, spawn: StalkerControl.Spawn, difficulty: CombatDifficulty, assets: StalkerAssets
    ) {
        self.assets = assets
        self.difficulty = difficulty
        state = StalkerControl(at: [p.x, p.z], yaw: yaw, spawn: spawn, assets: assets)
        shape = StalkerHull.first(assets)
        shapeYaw = yaw
        positionQ12 = p
        health = StalkerHealth(difficulty, map: assets.map)
        voice = StalkerVoice(assets.map.species)
        detected = spawn == .relentless
        pose = Self.pose(state, at: p, assets: assets)
    }

    /// The strike reads the right arm, so a turn of the head does not reach it.
    static func pose(_ state: StalkerControl, at p: Vector, assets: StalkerAssets) -> EnemyPose {
        EnemyPose(
            model: assets.model, sample: state.clock.playback.sample, position: p, yaw: state.yaw,
            turns: [.init(joint: head, yaw: state.twist, axes: .joint)])
    }

    mutating func hit(_ amount: Int, push: Vector) {
        health.hit(amount, push: push)
    }

    mutating func advance(
        _ view: StalkerView, in scene: Surroundings, random: inout CombatRandom,
        spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> Result {
        guard !health.gone else { return Result() }

        var result = Result()
        let step = view.step
        if health.receive(&state, at: positionQ12, player: view.point, delta: step.delta) {
            voice.request(.hurt, random: &random)
        }
        if state.aware { detected = true }
        result.grip = control(view, in: scene, random: &random, spill: spill)
        move(step, in: scene)

        state.clock.advance(delta: step.delta, speed: state.speed, assets: assets)
        state.watch(view, from: positionQ12)
        pose = Self.pose(state, at: positionQ12, assets: assets)
        result.strike = swipe.advance(
            state.clock, pose: pose, position: positionQ12, reach: reach, eye: eye,
            player: view.alive ? scene.harry.inner : nil, collision: scene.collision, poll: step.control > 0,
            assets: assets)
        fitHull()
        return result
    }

    /// The last step of an update, after the damage of its strike.
    mutating func cry(delta: Int, random: inout CombatRandom, emit: StalkerVoice.Emit) {
        guard !health.gone else { return }

        voice.update(delta: delta, unaware: !state.aware && state.state != .down, random: &random, emit: emit)
    }

    // Stalker_ControlUpdate
    private mutating func control(
        _ view: StalkerView, in scene: Surroundings, random: inout CombatRandom, spill: BloodLayout.Emit
    ) -> StalkerControl.Grip? {
        let step = view.step, p = positionQ12
        let trace = PursuitTrace(
            origin: position, collision: scene.collision, actors: scene.others, player: scene.harry)
        let harry = CombatSpace.world(view.point), aim = shape.aim
        let hidden = { trace.sightBlocked(to: harry, eyeHeight: aim, light: view.light) }

        switch state.state {
        case .haunt, .chase, .wander, .swipe:
            var voice = voice
            state.pursue(
                view, from: p, probe: trace, random: &random, hidden: hidden,
                onScreen: {
                    ScreenBox(p &+ Self.screenBox.low, p &+ Self.screenBox.high).isVisible(from: scene.camera)
                },
                cry: { voice.request($0, random: &$1) })
            self.voice = voice
        case .grab:
            let free = !state.caught
            let grip = state.hold(
                view, from: p, reach: reach, eye: eye, player: view.alive ? scene.harry.inner : nil,
                collision: scene.collision, assets: assets, random: &random)
            if free && state.caught { voice.request(.grab, random: &random) }
            return grip
        case .stagger: state.recover(step, random: &random)
        case .rise: state.rise(view, from: p, assets: assets, random: &random, hidden: hidden)
        case .down: health.lie(&state, step: step, assets: assets, difficulty: difficulty, random: &random)
        case .dead:
            if let pool = health.retire(&state, targeted: scene.targeted, delta: step.delta) {
                spill(pool, p, state.yaw, &random)
            }
        }
        return nil
    }

    // sharedFunc_800D67FC
    private mutating func move(_ step: CombatStep, in scene: Surroundings) {
        let offset = state.travel(delta: step.delta, gravity: step.gravityQ12)
        let actors = solid ? scene.others + [scene.harry] : []
        let move = scene.collision.combatMove(cylinder, at: position, offset: offset, actors: actors)
        positionQ12 = state.integrate(at: positionQ12, move: move)
    }

    // Stalker_CollisionUpdate
    private mutating func fitHull() {
        let hull = StalkerHull(state.clock, assets: assets)
        if let next = hull.shape { shape = next }
        shapeYaw = state.yaw

        switch hull.reach {
        case .fixed(let height): reach = height
        case .aim: reach = -GroanerMovement.q(shape.aim)
        case .unchanged: break
        }
    }
}
