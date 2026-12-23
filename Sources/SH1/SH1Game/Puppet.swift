import SHCore
import SH1Assets

/// A Puppet Nurse or a Puppet Doctor. The order is that of PuppetNurse_UpdateMain: damage, control, movement,
/// playback with its sounds, the hull and the attack.
struct Puppet: Sendable {
    typealias Vector = SIMD3<Int>

    /// Everything around it that one update reads.
    struct Surroundings {
        /// What its hands can reach.
        let harry: BodyVolume?
        let collision: TownCollision
        /// What stands in its way, Harry last.
        let obstacles: [ActorCylinder]
        /// Harry aims at it or finishes it. A dead body waits for him.
        let targeted: Bool
        /// Within 15 m, so the hull follows the joints.
        var visible = true
    }

    struct Result {
        var strike: EnemyStrike?
        /// Its grab has just reached Harry.
        var caught = false
        /// Cries and steps in order, each where it started.
        var sounds: [(cry: PuppetCry, point: Vector)] = []
    }

    /// The joint of the hand that slashes and grabs.
    private static let hand = 10

    let assets: PuppetAssets
    let look: PuppetLook
    private(set) var control: PuppetControl
    private(set) var health: PuppetHealth
    private(set) var hull = PuppetHull()
    private(set) var pose: EnemyPose
    private(set) var positionQ12: Vector
    private var slash = PuppetSlash()
    private var grab = PuppetGrab()

    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    /// CharaCollisionState_Ignore starts when Harry gives up the body.
    var solid: Bool { !health.gone }
    // The offsets of the hull are along the world's axes already.
    var cylinder: ActorCylinder {
        ActorCylinder(position: position, yaw: 0, shape: hull.shape, priority: control.fallen ? .high : .normal)
    }
    var body: BodyVolume { BodyVolume(position: position, yaw: 0, shape: hull.shape) }
    private var attack: MeleeSweep.Attack { assets.species == .nurse ? PuppetSlash.nurse : PuppetSlash.doctor }

    /// The original starts it with step 1 through 27. The palette of a Nurse also picks her traits.
    init(
        at p: Vector, yaw: Int, spawn: PuppetControl.Spawn, look: PuppetLook, difficulty: CombatDifficulty,
        assets: PuppetAssets
    ) {
        let traits = assets.traits[look.palette]
        self.assets = assets
        self.look = look
        control = PuppetControl(
            at: [p.x, p.z], yaw: yaw, spawn: spawn, traits: traits, difficulty: difficulty, tracks: assets.tracks)
        health = PuppetHealth(traits)
        positionQ12 = p
        pose = Self.pose(control, at: p, look: look, assets: assets)
    }

    private static func pose(
        _ control: PuppetControl, at p: Vector, look: PuppetLook, assets: PuppetAssets
    ) -> EnemyPose {
        EnemyPose(
            model: assets.model(look), sample: control.clock.sample, position: p, yaw: control.yaw,
            scale: control.traits.scale)
    }

    mutating func hit(_ amount: Int, attack: Int, push: Vector) {
        health.hit(amount, attack: attack, push: push)
    }

    mutating func advance(
        _ view: PuppetView, in surroundings: Surroundings, probe: any PursuitProbe, hidden: () -> Bool,
        random: inout CombatRandom, spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> Result {
        var result = Result()
        let step = view.step, start = positionQ12
        withoutActuallyEscaping(hidden) { hidden in
            var sounds = [(cry: PuppetCry, point: Vector)]()
            let scene = PuppetScene(
                view: view, position: start, probe: probe, hidden: hidden, cry: { sounds.append(($0, start)) })
            health.receive(&control, random: &random, cry: scene.cry)
            act(scene, targeted: surroundings.targeted, random: &random, spill: spill)
            // A state that begins runs at once.
            if control.step == .entry {
                act(scene, targeted: surroundings.targeted, random: &random, spill: spill)
            }
            result.sounds = sounds
        }

        move(step, in: surroundings)
        if let sound = animate(step) { result.sounds.append((sound, positionQ12)) }
        hull.fit(pose, at: positionQ12, visible: surroundings.visible, poll: step.control > 0)
        strike(view, in: surroundings, result: &result)
        return result
    }

    // PuppetNurse_Control
    private mutating func act(
        _ scene: PuppetScene, targeted: Bool, random: inout CombatRandom, spill: BloodLayout.Emit
    ) {
        switch control.state {
        case .slash: control.slash(scene)
        case .stagger: control.stagger(scene)
        case .fall, .kneel:
            if let pool = health.lie(&control, targeted: targeted, in: scene) {
                spill(pool, scene.position, control.yaw, &random)
            }
        case .grab: control.grab(scene)
        case .twitch, .shudder: control.suffer(scene)
        case .withdraw: control.withdraw(scene, random: &random)
        case .patrol: control.patrol(scene, random: &random)
        case .sway: control.sway(scene, random: &random)
        case .wander: control.wander(scene, random: &random)
        case .chase: control.chase(scene, random: &random)
        case .miss: control.miss(scene)
        }
    }

    // sharedFunc_800D03E4
    private mutating func move(_ step: CombatStep, in scene: Surroundings) {
        let offset = control.travel(step)
        let move = scene.collision.combatMove(
            cylinder, at: position, offset: offset, actors: solid ? scene.obstacles : [])
        positionQ12 = control.integrate(at: positionQ12, move: move, poll: step.control > 0)
    }

    // PuppetNurse_AnimUpdate. A sound starts when the key moves into its range.
    private mutating func animate(_ step: CombatStep) -> PuppetCry? {
        let last = assets.step(at: control.clock.frame)
        control.clock.advance(delta: step.delta, tracks: assets.tracks)
        pose = Self.pose(control, at: positionQ12, look: look, assets: assets)

        let next = assets.step(at: control.clock.frame)
        return next == last ? nil : next.flatMap(PuppetCry.init(rawValue:))
    }

    // sharedFunc_800D02E4
    private mutating func strike(_ view: PuppetView, in scene: Surroundings, result: inout Result) {
        let hand = pose.joint(Self.hand), clock = control.clock
        let eye = position - [0, GroanerMovement.metres(hull.top), 0]
        let target = view.health > 0 ? scene.harry : nil
        control.landed = false

        switch control.state {
        case .slash:
            grab = PuppetGrab()
            result.strike = slash.advance(
                attack, clock: clock, tracks: assets.tracks, hand: hand, yaw: control.yaw, eye: eye, player: target,
                collision: scene.collision, poll: view.step.control > 0)
            control.landed = result.strike != nil || view.struck
        case .grab:
            slash = PuppetSlash()
            result.caught = grab.lands(
                clock, tracks: assets.tracks, hand: hand, yaw: control.yaw, eye: eye, player: target,
                collision: scene.collision)
            control.landed = result.caught || view.struck
        default:
            slash = PuppetSlash()
            grab = PuppetGrab()
        }
    }
}
