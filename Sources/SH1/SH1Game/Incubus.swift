import SH1Assets

/// The boss at the end of the game for a Harry with the Aglaophotis, Incubus_Update.
///
/// It hovers over one place and turns to Harry. From time to time it lets down its guard, gathers lightning and throws
/// it at him. The logic runs on the frames of the original. Only what one sees of the body goes on between them.
struct Incubus: Sendable {
    typealias Vector = SIMD3<Int>

    /// Q12, how much of Harry's way the strikes aim ahead.
    private static let lead = 2867, easyLead = 819
    /// 0.65 in Q12, how high the camera looks for the height of its chest.
    private static let look = 2662
    /// The camera looks 0.002 m above the ground before that. Native Q12
    private static let firstLook = -8

    let assets: IncubusAssets
    private(set) var positionQ12: Vector
    private(set) var control: IncubusControl
    private(set) var lightning: Lightning
    private(set) var playback: EnemyPlayback<IncubusMotion>
    private(set) var hull: FinaleHull
    /// The body as it was on the last frame of the original, and as one sees it now.
    private(set) var pose: EnemyPose, shownPose: EnemyPose
    private(set) var events = [IncubusEvent]()
    /// The height that the camera looks at, `Vc_LookAtPositionYSet`. Native Q12
    private(set) var lookHeight = Self.firstLook
    /// How much of its light is gone in the scene after the fight, Q12.
    var fade = 0
    /// WorldGfx_CharaModelTransparentSet. The body lets the light behind it through in that scene.
    var isGlowing = false
    /// What the hits since the last frame did, Q12.
    private var damage = 0
    /// The key on the last frame of the original.
    private var lastKey: Int
    /// What it turned by on the last frame of the original, the time since then and the time that it stands for.
    private var turn = 0, turnTime = 0, turnSpan = 0

    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var body: BodyVolume { BodyVolume(position: position, yaw: 0, shape: hull.shape) }
    var cylinder: ActorCylinder { ActorCylinder(position: position, yaw: 0, shape: hull.shape) }

    /// Incubus_Init with func_800DD9D4, the start of the fight.
    init(at position: Vector, yaw: Int, difficulty: CombatDifficulty, harry: Vector, assets: IncubusAssets) {
        self.assets = assets
        positionQ12 = position
        control = IncubusControl(yaw: yaw, difficulty: difficulty)
        lightning = Lightning(.incubus, harry: harry, assets: assets.lightning)
        // Its wings begin with the last key.
        playback = EnemyPlayback(.flies, tracks: assets.tracks, key: assets.tracks[.flies].keys.upperBound)
        playback.link(.flies)
        lastKey = playback.frame
        pose = EnemyPose(model: assets.model, sample: playback.sample, position: position, yaw: yaw)
        shownPose = pose
        hull = FinaleHull(pose, at: position)
    }

    mutating func hit(_ amount: Int) { damage += amount }

    // MARK: - The scene before the fight

    /// Goes on with the pose in which the scene has left it. A blend between two motions begins again.
    mutating func fly(on scenePose: ProgramActor.Pose) {
        guard assets.tracks[.flies].keys.contains(scenePose.from), scenePose.to == scenePose.from + 1 else { return }

        playback.start(.flies, time: (scenePose.from << 12) + Int(scenePose.share * 4096))
        lastKey = playback.frame
    }

    // MARK: - The scene after the fight

    /// func_800DD9F8
    mutating func die() { control.die() }

    /// The track of the scene moves it.
    mutating func place(at position: Vector, yaw: Int) {
        positionQ12 = position
        control.face(yaw)
    }

    // MARK: - Update order

    mutating func advance(_ view: FinaleView, random: inout CombatRandom) {
        events = []
        turnTime += view.step.delta
        let bearing = assets.lightning.angle(
            view.harry.position.x - positionQ12.x, view.harry.position.z - positionQ12.z)
        if view.poll {
            let yaw = control.yaw
            control.take(damage, delta: view.step.control, hasRounds: view.hasRounds, isHarryDead: view.harry.isDead)
            damage = 0
            begin(
                control.act(
                    view.step.control, bearing: bearing, rests: playback.motion == .rests && !playback.active,
                    random: &random))
            turn = GroanerMovement.signed(control.yaw - yaw)
            turnTime = 0
            turnSpan = view.step.control
        }

        playback.advance(delta: view.step.delta, tracks: assets.tracks)
        shownPose = pose(yaw: shownYaw)
        guard view.poll else { return }

        cry()
        pose = pose(yaw: control.yaw)
        hull.fit(pose, at: positionQ12)
        fight(view, bearing: bearing, random: &random)
    }

    /// The wings go on as they beat.
    private mutating func begin(_ motion: IncubusMotion?) {
        guard let motion, motion != .flies || playback.motion != .flies || !playback.active else { return }

        playback.link(motion)
    }

    /// func_800DEE90. A sound begins with the first key that has it.
    private mutating func cry() {
        let sound = assets.sounds[playback.frame], last = assets.sounds[lastKey]
        lastKey = playback.frame
        guard let sound, sound != last, let cue = CombatCue(rawValue: sound.id) else { return }

        events.append(.play(cue, at: positionQ12, volume: sound.volume))
    }

    /// func_800DED68 and func_800DF074
    private mutating func fight(_ view: FinaleView, bearing: Int, random: inout CombatRandom) {
        let harry = view.harry, delta = view.step.control, pose = pose
        lightning.follow(harry.position, delta: delta, speed: view.difficulty == .easy ? Self.easyLead : Self.lead)
        control.attack(
            delta, bearing: bearing, source: pose.joint(IncubusControl.source), chest: harry.chest,
            lightning: &lightning, assets: assets.lightning, random: &random)
        if playback.motion != .flies || !playback.active {
            lookHeight = (pose.joint(IncubusControl.source).y * Self.look) >> 12
        }
        if control.runsLightning {
            lightning.advance(
                Lightning.Scene(
                    delta: delta, harry: harry.position, chest: harry.chest, assets: assets.lightning,
                    isAhead: view.isAhead),
                hands: { pose.joint($0) }, random: &random)
        }
        events += lightning.events.map(IncubusEvent.lightning)
    }

    private func pose(yaw: Int) -> EnemyPose {
        EnemyPose(model: assets.model, sample: playback.sample, position: positionQ12, yaw: yaw)
    }

    /// It turns once in a frame of the original. The steps in between share the turn.
    private var shownYaw: Int {
        guard turnTime < turnSpan else { return control.yaw }

        return control.yaw - turn + turn * turnTime / turnSpan
    }
}
