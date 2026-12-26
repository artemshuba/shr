import SH1Assets

/// MAP2_S02 JACK. Each slot resolves its control and motion, picks the
/// hull for the incoming animation and then builds the next pose.
package struct Romper: Sendable {
    typealias Vector = SIMD3<Int>

    struct Result {
        /// Where the jump caught Harry on this update.
        var contact: SIMD3<Float>?
        var drain: RomperDrain?
        /// The cry of the jump, from where he was before this update moved him.
        var cue: CombatCue?
    }

    private static let hips = 2

    let assets: RomperAssets
    let difficulty: CombatDifficulty
    var state: RomperControl
    package private(set) var pose: EnemyPose
    private(set) var hull: RomperHull
    private(set) var positionQ12: Vector
    private(set) var health: RomperHealth
    /// The native height of the street below him, if there is one.
    private(set) var floor: Int?
    private(set) var voice = RomperVoice()
    private var sweep = MeleeSweep()
    private var struck = false
    private var drained = false

    var healthQ12: Int { health.amount }
    /// Other actors, shots and swings can touch him, and he collides with them.
    var solid: Bool { !state.passable }
    package var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var cylinder: ActorCylinder { ActorCylinder(position: position, yaw: state.yaw, shape: hull.shape) }
    var body: BodyVolume { BodyVolume(position: position, yaw: state.yaw, shape: hull.shape) }

    init(at p: Vector, yaw: Int, difficulty: CombatDifficulty, assets: RomperAssets, random: inout CombatRandom) {
        self.assets = assets
        self.difficulty = difficulty
        health = RomperHealth(difficulty, random: &random)
        positionQ12 = p
        state = RomperControl(at: [p.x, p.z], yaw: yaw, assets: assets)
        hull = RomperHull(state.clock, assets: assets)
        pose = Self.pose(state, at: p, assets: assets)
    }

    /// The hips and both legs lead the body into a turn.
    static func pose(_ state: RomperControl, at position: Vector, assets: RomperAssets) -> EnemyPose {
        EnemyPose(
            model: assets.model, sample: state.clock.sample, position: position, yaw: state.yaw,
            turns: [.init(joint: hips, yaw: state.twist)])
    }

    /// `struck` is Harry's side of the grab, `harry` his current cylinder. `others` keeps the slot order
    /// and `slotsBefore` counts those in front of JACK.
    mutating func advance(
        _ view: RomperView, harry: ActorCylinder, struck isHarryStruck: Bool, collision: TownCollision,
        others: [ActorCylinder], slotsBefore: Int = 0, targeted: Bool = false, random: inout CombatRandom,
        spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> Result {
        var result = Result()
        suffer(view, collision: collision, random: &random)

        switch state.control {
        case .crouch, .wander, .chase, .creep:
            let trace = PursuitTrace(origin: position, collision: collision, actors: others, player: harry)
            let target = CombatSpace.world(view.player.point), eye = hull.shape.aim
            state.pursue(view, from: positionQ12, probe: trace, assets: assets, random: &random) {
                trace.sightBlocked(to: target, eyeHeight: eye, light: view.light)
            }
            if state.control == .leap { sweep = MeleeSweep() }
        case .leap:
            let grab = state.leap(from: positionQ12, to: view.player, delta: view.step.delta)
            if grab?.audible == true { result.cue = .jackLeap }
            result.contact = grab.flatMap {
                seize(
                    $0, view, harry: harry, isStruck: isHarryStruck, collision: collision, others: others,
                    slotsBefore: slotsBefore)
            }
        case .recoil: state.recoil(delta: view.step.delta, assets: assets)
        case .tumble:
            health.tumble(&state, delta: view.step.delta, assets: assets, difficulty: difficulty, random: &random)
        case .retire: health.retire(&state, at: positionQ12, targeted: targeted, random: &random, spill: spill)
        case .pin:
            result.drain = state.pin(at: positionQ12, holding: isHarryStruck, delta: view.step.delta, random: &random)
            drained = result.drain != nil
        case .release:
            if view.step.control > 0 { state.release(random: &random) }
        }

        move(view, harry: harry, collision: collision, others: others)
        return result
    }

    /// What Harry reads under him before this update.
    func captor(of harry: PlayerPin.Placement) -> PlayerPin.Captor {
        PlayerPin.Captor(
            point: [positionQ12.x, positionQ12.z], yaw: state.yaw, time: state.clock.time,
            spot: state.pinTarget ?? harry.point)
    }

    mutating func hit(_ amount: Int) {
        health.hit(amount)
    }

    /// Runs after the pose of this update, like the Groaner's.
    mutating func audio(delta: Int, random: inout CombatRandom, emit: RomperVoice.Emit) {
        voice.update(
            delta: delta, clock: state.clock, health: healthQ12, struck: struck, drained: drained,
            random: &random, emit: emit)
        struck = false
        drained = false
    }

    // Damage comes before the control, so the reaction starts on this update.
    private mutating func suffer(_ view: RomperView, collision: TownCollision, random: inout CombatRandom) {
        let player = view.player.point
        if view.step.control > 0 {
            let floor = collision.streetSurface([positionQ12.x, positionQ12.z])
            health.fall(to: positionQ12.y, floor: floor, random: &random)
        }
        struck = health.receive(&state, player: [player.x, player.z], difficulty: difficulty)
    }

    /// The catch at keys 5 and 6 of the jump. Combat_AttackPerform reports any attack that Harry has not answered yet,
    /// so a hit by someone else passes for a catch.
    private mutating func seize(
        _ grab: RomperGrab, _ view: RomperView, harry: ActorCylinder, isStruck: Bool, collision: TownCollision,
        others: [ActorCylinder], slotsBefore: Int
    ) -> SIMD3<Float>? {
        let point = grab.contact(
            &sweep, from: positionQ12, eye: body.center, player: harry.inner, collision: collision)
        guard point != nil || isStruck else { return nil }

        // Harry stops where the street lets him. He meets the enemies in slot order, JACK included.
        let start = view.player.point
        var obstacles = others
        obstacles.insert(cylinder, at: slotsBefore)
        state.catchPlayer(from: positionQ12, player: view.player) { spot in
            let shift = SIMD3(spot.x - start.x, 0, spot.y - start.z)
            let move = collision.combatMove(
                harry, at: CombatSpace.world(start), offset: shift, actors: obstacles,
                playerYaw: view.player.yaw)
            return [start.x + move.offset.x, start.z + move.offset.z]
        }
        return point
    }

    private mutating func move(
        _ view: RomperView, harry: ActorCylinder, collision: TownCollision,
        others: [ActorCylinder]
    ) {
        let delta = view.step.delta
        let offset = state.travel(delta: delta, gravity: view.step.gravityQ12)
        let actors = solid ? others + [harry] : []
        let step = collision.combatMove(
            cylinder, at: position, offset: offset, actors: actors, staysOnFloor: true)
        positionQ12 = state.integrate(at: positionQ12, move: step, playerHeight: view.player.point.y, delta: delta)
        hull = RomperHull(state.clock, assets: assets)
        state.animate(delta: delta, assets: assets)
        pose = Self.pose(state, at: positionQ12, assets: assets)
        let ground = collision.streetSurface([positionQ12.x, positionQ12.z])
        floor = ground.material == 0 ? nil : ground.height
    }
}
