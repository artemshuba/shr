import SH1Assets

/// The boss at the end of the game without the Aglaophotis, MonsterIncubator_Update.
///
/// The Incubator floats in one place and turns to Harry. From time to time it lets down its guard, gathers lightning
/// and throws it at him. Whoever comes too close is thrown back. The logic runs on the frames of the original. Only
/// what one sees of the body goes on between them.
struct MonsterIncubator: Sendable {
    typealias Vector = SIMD3<Int>

    /// 2.5 m in Q12, how close Harry can come.
    private static let reach = 10240
    /// Q12, how much of Harry's way the strikes aim ahead.
    private static let lead = 2867, easyLead = 819
    /// Q8(0.5)
    private static let pushVolume = 128
    private static let chestJoint = 1

    let assets: MonsterIncubatorAssets
    private(set) var positionQ12: Vector
    private(set) var control: MonsterIncubatorControl
    private(set) var lightning: Lightning
    private(set) var wave = ShockWave()
    private(set) var playback: EnemyPlayback<MonsterIncubatorMotion>
    private(set) var hull = FinaleHull()
    /// The body as it was on the last frame of the original, and as one sees it now.
    private(set) var pose: EnemyPose, shownPose: EnemyPose
    private(set) var events = [MonsterIncubatorEvent]()
    /// What it does in the scene after the fight. Nil until then.
    private(set) var fall: IncubatorFall?
    /// What the hits since the last frame did, Q12.
    private var damage = 0
    /// What it turned by on the last frame of the original, the time since then and the time that it stands for.
    private var turn = 0, turnTime = 0, turnSpan = 0

    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    /// The joint of its chest, which its light follows. Native Q12
    var chest: Vector { pose.joint(Self.chestJoint) }
    var body: BodyVolume { BodyVolume(position: position, yaw: 0, shape: hull.shape) }
    var cylinder: ActorCylinder { ActorCylinder(position: position, yaw: 0, shape: hull.shape) }

    /// MonsterIncubator_Init
    init(
        at position: Vector, yaw: Int, phase: MonsterIncubatorControl.Phase = .rests, difficulty: CombatDifficulty,
        harry: Vector, assets: MonsterIncubatorAssets
    ) {
        self.assets = assets
        positionQ12 = position
        control = MonsterIncubatorControl(phase, yaw: yaw, difficulty: difficulty)
        lightning = Lightning(.incubator, harry: harry, assets: assets.lightning)
        // It comes from the last pose of the scene before.
        playback = EnemyPlayback(.rise, tracks: assets.tracks, key: assets.tracks[.rise].keys.upperBound)
        playback.link(.rise)
        pose = EnemyPose(model: assets.model, sample: playback.sample, position: position, yaw: yaw)
        shownPose = pose
        hull.fit(pose, at: position)
    }

    /// func_800DFB74, the scene before the fight has ended.
    mutating func begin() { control.begin() }

    mutating func hit(_ amount: Int) { damage += amount }

    // MARK: - The scene after the fight

    /// func_800E94AC. Incubator_Update takes the place of the boss's own update, and its lightning is gone.
    mutating func beginFall() {
        events = []
        fall = IncubatorFall(from: playback, tracks: assets.fallTracks)
    }

    /// - Parameter fade: How much of its light is gone, Q12.
    mutating func lie(at position: Vector, yaw: Int, fade: Int) {
        positionQ12 = position
        fall?.yaw = yaw
        fall?.fade = fade
    }

    // MARK: - Update order

    mutating func advance(_ view: FinaleView, random: inout CombatRandom) {
        events = []
        guard fall == nil else {
            fall?.playback.advance(delta: view.step.delta, tracks: assets.fallTracks)
            placeFall()
            return
        }
        guard control.phase != .still else { return }

        turnTime += view.step.delta
        let bearing = bearing(of: view.harry.position)
        if view.poll {
            let floats = playback.motion == .float && !playback.active, yaw = control.yaw
            control.take(
                damage, delta: view.step.control, hasRounds: view.hasRounds, isHarryDead: view.harry.isDead)
            damage = 0
            control.act(view.step.control, bearing: bearing, floats: floats, random: &random)
            turn = GroanerMovement.signed(control.yaw - yaw)
            turnTime = 0
            turnSpan = view.step.control
        }

        playback.advance(delta: view.step.delta, tracks: assets.tracks)
        shownPose = pose(yaw: shownYaw)
        guard view.poll else { return }

        pose = pose(yaw: control.yaw)
        hull.fit(pose, at: positionQ12)
        fight(view, bearing: bearing, random: &random)
    }

    /// func_800E0670 and func_800E0914
    private mutating func fight(_ view: FinaleView, bearing: Int, random: inout CombatRandom) {
        let harry = view.harry, delta = view.step.control, pose = pose
        lightning.follow(harry.position, delta: delta, speed: view.difficulty == .easy ? Self.easyLead : Self.lead)
        control.attack(
            delta, bearing: bearing, hands: MonsterIncubatorControl.hands.map { pose.joint($0) }, chest: harry.chest,
            lightning: &lightning, assets: assets.lightning, random: &random)

        let way = harry.position &- positionQ12, push = lightning.events.count
        if !harry.isDead, EnemyBearing(way, yaw: 0).distance < Self.reach {
            events.append(.push(heading: bearing))
            events.append(.play(.repulse, at: harry.position, volume: Self.pushVolume))
            wave.start(at: harry.position, yaw: bearing)
        }

        lightning.advance(
            Lightning.Scene(
                delta: delta, harry: harry.position, chest: harry.chest, assets: assets.lightning, isAhead: view.isAhead
            ),
            hands: { pose.joint($0) }, random: &random)
        wave.advance(delta, random: &random, project: view.project)
        let struck = lightning.events.map(MonsterIncubatorEvent.lightning)
        events = struck[..<push] + events + struck[push...]
    }

    private mutating func placeFall() {
        guard let fall else { return }

        pose = EnemyPose(model: assets.model, sample: fall.playback.sample, position: positionQ12, yaw: fall.yaw)
        shownPose = pose
    }

    private func bearing(of harry: Vector) -> Int {
        assets.lightning.angle(harry.x - positionQ12.x, harry.z - positionQ12.z)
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
