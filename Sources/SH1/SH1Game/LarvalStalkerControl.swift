import SH1Assets

/// Mind and legs of a Larval Stalker. It wanders, comes closer to Harry, runs from his haste and fades away once
/// it has run enough.
///
/// The original also has a grab, wounds and a death. None of them can start: control 5 has no caller, and
/// LarvalStalker_Init takes the enemy out of all collisions, so neither a hit nor a finishing move reaches it.
struct LarvalStalkerControl: Sendable {
    typealias Vector = SIMD3<Int>

    /// Native control IDs.
    enum State: Int, Sendable {
        /// Faded away. The slot is released a little later.
        case vanished = 1
        /// Walks straight on.
        case roam
        /// Stands, or turns on the spot.
        case linger
        /// Walks up to Harry.
        case approach
        /// Runs on after a long flight, without tiring. Ends far from Harry.
        case retreat = 6
        /// Stands and watches Harry.
        case watch
        case flee
        /// Lies on the ground after a fall.
        case trip
    }

    /// LarvalStalker_Init
    private static let firstKey = 162

    var state = State.linger
    private(set) var playback: EnemyPlayback<LarvalStalkerMotion>
    var speed = 0
    private(set) var fallSpeed = 0
    var yaw: Int
    /// angle_108. The way it turns to. While it lingers, what is left of its turn.
    var heading = 0
    /// Where Harry was when it last knew.
    private(set) var target: SIMD2<Int>
    /// timer_EC. Time spent watching, or the age of ``heading`` in flight.
    var wait = 0
    /// timer_F0. How long it has fled.
    var flight = 0
    /// timer_10A. It fades once this is full.
    private(set) var fatigue = 0
    /// field_EA. Rises with every approach, up to 2. It then waits less, comes closer and bears more haste.
    var courage = 0
    /// Flag_3. Something stopped it, so it follows ``heading`` for a while.
    var avoiding = false
    /// Close to Harry it now and then turns towards a point next to him. The original decides on every update,
    /// SHR for a whole PAL poll.
    var sidling = false
    /// angle_100 and angle_102, a Q12 step on top of the speed. Used up by ``travel(delta:gravity:)``.
    var pull = SIMD2<Int>.zero
    /// It has moved since the last PAL poll.
    private var progressed = false

    /// It has run enough and starts to fade.
    var spent: Bool { fatigue >= Self.exhaustion }

    init(at point: SIMD2<Int> = .zero, yaw: Int, player: SIMD2<Int>, assets: LarvalStalkerAssets) {
        self.yaw = yaw
        target = player
        playback = EnemyPlayback(.idle, tracks: assets.tracks, key: Self.firstKey)
        playback.link(.idle)
    }

    mutating func link(_ motion: LarvalStalkerMotion) {
        playback.link(motion)
    }

    /// LarvalStalker_ControlUpdate. `radius` is its own cylinder, `hidden` answers whether the street hides Harry.
    /// True when it cries out.
    mutating func act(
        _ view: LarvalStalkerView, from p: Vector, radius: Int, assets: LarvalStalkerAssets,
        probe: some PursuitProbe, hidden: () -> Bool, random: inout CombatRandom
    ) -> Bool {
        let senses = LarvalStalkerSenses(view.light), harry = EnemyBearing(view.point &- p, yaw: yaw)
        // The distances below lag one update behind Harry.
        let range = EnemyBearing([target.x - p.x, 0, target.y - p.z], yaw: yaw).distance
        yaw = GroanerMovement.signed(yaw)
        if harry.distance < senses.memory { target = [view.point.x, view.point.z] }

        let scene = Scene(
            view: view, senses: senses, point: p, turn: harry.turn, range: range, contact: radius + view.radius)
        switch state {
        case .vanished: speed = 0
        case .roam: roam(scene, probe: probe, hidden: hidden, random: &random)
        case .linger: linger(scene, probe: probe, hidden: hidden, random: &random)
        case .approach: return approach(scene, probe: probe, random: &random)
        case .watch: return watch(scene, probe: probe)
        case .retreat: return retreat(scene, probe: probe, random: &random)
        case .flee: return flee(scene, probe: probe, random: &random)
        case .trip: lie(scene, assets: assets, random: &random)
        }
        return false
    }

    /// The first half of sharedFunc_800D140C. Returns the native Q12 displacement.
    mutating func travel(delta: Int, gravity: Int) -> Vector {
        fallSpeed += gravity >> 1
        defer { pull = .zero }

        let offset = EnemyStride.offset(speed: speed, delta: delta, along: yaw)
        return [offset.x + pull.x, (delta * fallSpeed) >> 12, offset.y + pull.y]
    }

    /// The second half. When it did not get anywhere it looks for a way that leads away from Harry.
    ///
    /// The original asks on every update. At 120 Hz the first steps round to nothing, so SHR asks on the PAL poll
    /// whether anything has moved since the last one.
    mutating func integrate(
        at p: Vector, move: CombatMove, step: CombatStep, probe: some PursuitProbe, random: inout CombatRandom
    ) -> Vector {
        var next = p &+ move.offset
        if next.y > move.height {
            next.y = move.height
            fallSpeed = 0
        }

        progressed = progressed || move.offset.x != 0 || move.offset.z != 0
        guard step.control > 0 else { return next }

        if speed > 0 && !progressed {
            heading = way(from: next, distance: Self.shortWay, probe: probe, random: &random) ?? Self.noWay
            avoiding = true
        }
        progressed = false
        return next
    }

    // sharedFunc_800D1524
    mutating func animate(delta: Int, assets: LarvalStalkerAssets) {
        let track = assets.tracks[playback.motion]
        let rate =
            if !playback.active { track.link } else if playback.motion == .run { speed * Self.stride } else {
                track.rate
            }
        playback.tick(delta: delta, rate: rate, keys: track.keys, following: track.next)
    }

    /// Chara_MoveSpeedUpdate
    mutating func accelerate(to limit: Int, by rate: Int, delta: Int) {
        let change = (delta * rate) >> 12
        speed = speed > limit ? max(limit, speed - change) : min(limit, speed + change)
    }

    /// `share` is the Q12 part of the step that tires it.
    mutating func tire(_ share: Int, delta: Int) {
        fatigue = min(fatigue + (delta * share) >> 12, Self.exhaustion)
    }

    /// A random free way of this length that ends far from Harry.
    func way(
        from p: Vector, distance: Int, probe: some PursuitProbe, random: inout CombatRandom
    ) -> Int? {
        probe.heading(
            toward: [target.x - p.x, target.y - p.z], distance: distance, approach: false, random: &random)
    }
}

extension LarvalStalkerControl {
    /// What every state reads.
    struct Scene {
        let view: LarvalStalkerView
        let senses: LarvalStalkerSenses
        let point: Vector
        /// From its nose to Harry.
        let turn: Int
        /// The distance to ``LarvalStalkerControl/target``.
        let range: Int
        /// The distance at which both cylinders touch.
        let contact: Int

        var delta: Int { view.step.delta }
        var poll: Bool { view.step.control > 0 }
    }

    /// 3.5 s. A step of flight adds a random share of itself, half on average.
    static let exhaustion = 14336
    /// Keys per metre of a run.
    private static let stride = 32
    /// Los_CharaHeadingAngleGet answers a full turn when every way is blocked.
    static let noWay = 4096
    /// Length of the way around an obstacle, 1 m.
    private static let shortWay = 4096
}
