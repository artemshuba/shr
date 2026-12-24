import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// One Stalker in the pose that the first hit finds it in. Times are Q12
/// seconds.
///
/// EUR stalker.c with sharedFunc_800D3308 and controls 7 to 10,
/// chara/combat.c 104–940 and 1172–1945, chara/anim.c, collision/los.c,
/// view/vw_calc.c and Savegame_EnemyStateUpdate at ae9ba34, compiled for the
/// host as MAP7_S02 (see MumblerTests for the others) with the PAL CLD2.ANM, its animation rows and the weapon
/// table. The first Stalker_Update has no time and only initializes, then the
/// pose is set. Damage is added before the update. Harry stands still and has
/// no health to lose. Stubs: flat ground without walls, sound and blood, so
/// their random draws are absent. Rounded sine and arctangent, floored square
/// root, the SQRT table of the PAL disc. The PAL poll gates what PursuitReplay
/// lists, and the rolls that end controls 7, 8 and 9.
struct HitReplay {
    struct Blow {
        enum Damage {
            case points(Int)
            /// Exactly this much Q12 health is left.
            case leave(Int)
        }

        let at: Int
        let damage: Damage
        let push: SIMD3<Int>

        init(at: Int, _ damage: Damage, push: SIMD3<Int> = .zero) {
            self.at = at
            self.damage = damage
            self.push = push
        }
    }

    /// Keys of one motion to start the grid from.
    struct Pose {
        let state: StalkerControl.State
        let motion: StalkerMotion
        var step = 1
    }

    static let cases = [
        Self(blows: [Blow(at: 1, .points(20), push: [0, -900, -2000])]),
        Self(player: [0, 0, 20000], blows: [Blow(at: 1, .points(49)), Blow(at: 410, .points(2))]),
        Self(player: [0, 0, 20000], blows: [Blow(at: 1, .points(49)), Blow(at: 205, .points(2))]),
        Self(
            difficulty: .easy,
            blows: [
                Blow(at: 1, .points(35), push: [3000, 0, 0]), Blow(at: 500, .points(35)), Blow(at: 4000, .points(35)),
            ]),
        Self(
            difficulty: .hard,
            blows: [Blow(at: 1, .points(99)), Blow(at: 2000, .points(99)), Blow(at: 6000, .points(101))]),
        Self(tenths: 120, blows: [Blow(at: 1, .leave(409601), push: [0, 0, -6000]), Blow(at: 9000, .leave(409600))]),
        Self(tenths: 200, blows: [Blow(at: 1, .leave(409600), push: [0, 0, -9000])]),
        Self(difficulty: .easy, tenths: 200, blows: [Blow(at: 1, .leave(409600))]),
        Self(
            difficulty: .hard, player: [0, 0, -6000], tenths: 200,
            blows: [Blow(at: 1, .leave(696320), push: [0, 0, 5000])]),
        Self(
            player: [0, 0, -5000], tenths: 250,
            blows: [Blow(at: 1, .leave(368640)), Blow(at: 9000, .points(20)), Blow(at: 20000, .points(20))]),
        Self(
            tenths: 120,
            blows: [
                Blow(at: 1, .points(120)), Blow(at: 4000, .points(100)), Blow(at: 8000, .points(60)),
                Blow(at: 12000, .points(60)), Blow(at: 16000, .points(200)),
            ]),
        Self(aimed: 20480, tenths: 140, blows: [Blow(at: 1, .points(2000), push: [9000, -3000, -20000])]),
        Self(speed: 4000, player: [0, 0, -9000], tenths: 140, blows: [Blow(at: 1, .points(2000))]),
        Self(
            difficulty: .hard, aimed: 36864, tenths: 180,
            blows: [Blow(at: 1, .leave(614400)), Blow(at: 8000, .points(2000))]),
        Self(
            state: .down, motion: .downBack, key: 420, speed: 0, tenths: 150,
            blows: [
                Blow(at: 1, .leave(413696)), Blow(at: 9000, .points(60), push: [500, 0, 500]),
                Blow(at: 14000, .points(60)), Blow(at: 20000, .points(2000)),
            ]),
        Self(
            state: .down, motion: .downFront, key: 325, speed: 0, tenths: 150,
            blows: [Blow(at: 3000, .points(60)), Blow(at: 9000, .points(60)), Blow(at: 15000, .points(60))]),
        Self(
            state: .down, motion: .downThrown, key: 335, speed: 0, tenths: 150,
            blows: [Blow(at: 3000, .points(60)), Blow(at: 9000, .points(60)), Blow(at: 15000, .points(2000))]),
        Self(
            state: .grab, motion: .holdBehind, key: 75, speed: 0, player: [0, 0, 1556], facing: 0, frees: 9000,
            tenths: 140, blows: [Blow(at: 3000, .points(20)), Blow(at: 6000, .points(60))]),
        Self(
            state: .grab, motion: .holdFront, key: 88, speed: 0, player: [0, 0, 2170], frees: 9000, tenths: 200,
            blows: [Blow(at: 3000, .leave(368640))]),
        Self(
            state: .grab, motion: .holdFront, key: 88, speed: 0, player: [0, 0, 2170], frees: 5000, tenths: 200,
            blows: [Blow(at: 9000, .points(30))]),
        Self(
            state: .swipe, motion: .swipe, key: 52, player: [0, 0, 3400], tenths: 100,
            blows: [Blow(at: 200, .points(60))]),
        Self(
            state: .swipe, motion: .swipe, key: 52, player: [0, 0, 3400], tenths: 140,
            blows: [Blow(at: 200, .leave(409600))]),
        Self(
            spawn: .harmless, state: .wander, speed: 0, player: [0, 0, 30000], tenths: 120,
            blows: [Blow(at: 3000, .points(10))]),
        Self(
            spawn: .strolling, state: .wander, speed: 1000, player: [0, 0, 30000], tenths: 120,
            blows: [Blow(at: 3000, .points(10)), Blow(at: 8000, .points(60))]),
        Self(
            state: .rise, motion: .stand, key: 440, speed: 0, player: [0, 0, 32000], light: .lamp, tenths: 60, blows: []
        ),
        Self(
            state: .rise, motion: .riseBack, key: 110, speed: 0, player: [0, 0, 33000], light: .lamp, tenths: 60,
            blows: []),
        Self(
            state: .rise, motion: .riseFront, key: 131, speed: 0, player: [0, 0, 1700], light: .dark, tenths: 60,
            blows: []),
        Self(state: .rise, motion: .riseThrown, key: 160, speed: 0, light: .dark, noise: 60, tenths: 60, blows: []),
        Self(
            state: .rise, motion: .riseBack, key: 110, speed: 0, player: [0, 0, 30721], tenths: 60,
            blows: [Blow(at: 2600, .points(30))]),
        Self(speed: 2000, height: -9000, tenths: 120, blows: [Blow(at: 1, .points(2000), push: [0, -20000, 3000])]),
        Self(
            state: .grab, motion: .grabBehind, key: 465, speed: 500, player: [0, 0, 2600], facing: 0, frees: 4000,
            blows: [Blow(at: 1, .points(60)), Blow(at: 500, .points(60))]),
        Self(
            spawn: .swiping, speed: -2000, yaw: 700, player: [3000, 0, 3000], tenths: 100,
            blows: [
                Blow(at: 1, .points(30), push: [-900, 0, 300]), Blow(at: 300, .points(30), push: [-900, 0, 300]),
                Blow(at: 3000, .points(60)),
            ]),
        Self(
            difficulty: .easy, player: [0, 0, 20000], tenths: 60,
            blows: [Blow(at: 1, .leave(532480)), Blow(at: 9000, .leave(409600))]),
        Self(
            difficulty: .easy, player: [0, 0, 20000], tenths: 60,
            blows: [Blow(at: 1, .leave(532480)), Blow(at: 9000, .leave(409601))]),
    ]

    static let poses = [
        Pose(state: .chase, motion: .walk, step: 3), Pose(state: .swipe, motion: .swipe, step: 4),
        Pose(state: .swipe, motion: .finishStride, step: 5), Pose(state: .grab, motion: .grabFront, step: 5),
        Pose(state: .grab, motion: .grabBehind, step: 5), Pose(state: .grab, motion: .holdBehind, step: 6),
        Pose(state: .grab, motion: .holdFront, step: 6), Pose(state: .stagger, motion: .recoilFront),
        Pose(state: .stagger, motion: .recoilBehind, step: 5), Pose(state: .stagger, motion: .stand, step: 5),
        Pose(state: .rise, motion: .riseBack), Pose(state: .rise, motion: .riseFront),
        Pose(state: .rise, motion: .riseThrown), Pose(state: .down, motion: .fallBack, step: 4),
        Pose(state: .down, motion: .fallFront, step: 4), Pose(state: .down, motion: .downBack, step: 4),
        Pose(state: .down, motion: .downFront, step: 4), Pose(state: .down, motion: .downThrown, step: 3),
        Pose(state: .down, motion: .shakenOff, step: 4), Pose(state: .down, motion: .letGo, step: 3),
        Pose(state: .down, motion: .relapseLow, step: 2), Pose(state: .down, motion: .relapseHigh, step: 2),
        Pose(state: .down, motion: .relapseMiddle, step: 4), Pose(state: .down, motion: .relapseFrontLow, step: 3),
        Pose(state: .down, motion: .relapseFrontHigh, step: 4), Pose(state: .down, motion: .hitBack, step: 4),
        Pose(state: .down, motion: .hitFront, step: 4), Pose(state: .down, motion: .hitThrown, step: 4),
        Pose(state: .down, motion: .buckle, step: 3), Pose(state: .down, motion: .relapseLowBehind, step: 2),
        Pose(state: .down, motion: .relapseMiddleBehind, step: 4),
        Pose(state: .down, motion: .relapseHighBehind, step: 2), Pose(state: .down, motion: .sinkThrown, step: 5),
    ]

    var difficulty = CombatDifficulty.normal
    var spawn = StalkerControl.Spawn.hunting
    var state = StalkerControl.State.chase
    var motion = StalkerMotion.walk
    var linking = false
    var key = 485
    var speed = 3000, height = 0, yaw = 0
    var player: SIMD3<Int> = [0, 0, 9000]
    var facing = 2048
    var light = EnemyLight.day
    var noise = 0
    /// Harry aims at it until then.
    var aimed = 0
    /// He breaks free this long after a catch.
    var frees = Int.max
    /// Length of the run in tenths of a second.
    var tenths = 80
    /// Harry's Q12 speed along native X and Z.
    var walk = SIMD2<Int>.zero
    /// Enemies may not start an attack.
    var protected = false
    /// Harry is silent from then on.
    var hush = Int.max
    var blows: [Blow]

    /// Every pose takes four sizes of hits from two sides, the difficulties in
    /// turn, and a second hit after half a second.
    static func grid(_ pose: Pose, assets: StalkerAssets) -> [Self] {
        let keys = assets.tracks[pose.motion].keys
        // The gait stops one key short of its loop in a stride before a swipe.
        let first = pose.motion == .finishStride ? 493 : keys.lowerBound
        let last = pose.motion == .finishStride ? 505 : keys.upperBound
        let starts = [nil] + stride(from: first, through: last, by: pose.step).map { Optional($0) }
        var cases = [Self]()
        for key in starts {
            for size in 0..<4 {
                for back in [false, true] {
                    let difficulty: CombatDifficulty = [.easy, .normal, .hard][cases.count % 3]
                    let damage: Blow.Damage =
                        switch size {
                        case 0: .points(20)
                        case 1: .points(110)
                        case 2: .leave((difficulty == .hard ? 180 : 100) * 4096)
                        default: .points(2000)
                        }
                    cases.append(
                        Self(
                            difficulty: difficulty, state: pose.state, motion: pose.motion, linking: key == nil,
                            key: key ?? 440, speed: 1500, player: [0, 0, back ? -3000 : 3000], frees: 3000, tenths: 20,
                            blows: [
                                Blow(at: 1, damage, push: [400, -300, back ? 900 : -900]),
                                Blow(at: 2048, .points(40), push: [-300, 0, 200]),
                            ]))
                }
            }
        }
        return cases
    }

    /// `voiced` adds the cries, their random draws and the voice's state.
    func run(
        seed: Int, hz: Int, voiced: Bool = false, assets: StalkerAssets, collision: TownCollision,
        tally: inout HitTally, observe: (HitActor) -> Void = { _ in }
    ) {
        var actor = HitActor(self, seed: seed, voiced: voiced, assets: assets, collision: collision)
        var phase = 0, next = 0
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }

            while next < blows.count && now + 1 >= blows[next].at {
                let blow = blows[next]
                switch blow.damage {
                case .points(let n): actor.health.hit(n * 4096, push: blow.push)
                case .leave(let n): actor.health.hit(actor.health.amount - n, push: blow.push)
                }
                next += 1
            }

            let row = actor.advance(at: now, step: CombatStep(delta: dt, control: poll ? 164 : 0))
            tally.add(row, state: actor.stalker.state)
            observe(actor)
            if actor.health.gone {
                tally.removed += 1
                break
            }
        }
        if actor.health.amount <= 0 { tally.dead += 1 }
    }
}

struct HitTally {
    var check: UInt32 = 0
    var updates = 0, dead = 0, removed = 0
    var states = [StalkerControl.State: Int]()

    mutating func add(_ row: [Int], state: StalkerControl.State) {
        for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
        updates += 1
        states[state, default: 0] += 1
    }
}

/// The parts of a Stalker in the order of Stalker_Update, until a live actor
/// joins them.
struct HitActor {
    let replay: HitReplay
    let assets: StalkerAssets
    let collision: TownCollision
    var stalker: StalkerControl
    var health: StalkerHealth
    private(set) var random: CombatRandom
    private var swipe = StalkerSwipe()
    private var foresight = StalkerForesight()
    private(set) var p: SIMD3<Int>
    private var reach = 0, top: Float = 0
    private var caught: Int?
    private var harry = SIMD3<Int>.zero
    /// Nil leaves the cries out with their draws, like the first reference.
    private var voice: StalkerVoice?

    init(_ replay: HitReplay, seed: Int, voiced: Bool, assets: StalkerAssets, collision: TownCollision) {
        self.replay = replay
        self.assets = assets
        self.collision = collision
        voice = voiced ? StalkerVoice(assets.map.species) : nil
        random = CombatRandom(seed: UInt32(seed))
        health = StalkerHealth(replay.difficulty, map: assets.map)
        p = [0, replay.height, 0]

        stalker = StalkerControl(yaw: replay.yaw, spawn: replay.spawn, assets: assets)
        stalker.state = replay.state
        stalker.speed = replay.speed
        stalker.rising = replay.state == .rise && replay.motion != .stand
        var playback = StalkerPlayback(
            replay.motion, tracks: assets.tracks, key: replay.key, fraction: replay.linking ? 0 : 1000)
        if replay.linking { playback.link(replay.motion) }
        stalker.clock = StalkerClock(playback)

        let holding = replay.motion == .holdBehind || replay.motion == .holdFront
        stalker.attacking = replay.state == .swipe || (replay.state == .grab && !holding)
        stalker.grabbing = replay.state == .grab
        if holding {
            stalker.caught = true
            stalker.wait = 4096
            caught = 0
        }
    }

    mutating func advance(at now: Int, step: CombatStep) -> [Int] {
        harry = replay.player &+ [(replay.walk.x * now) >> 12, 0, (replay.walk.y * now) >> 12]
        foresight.follow([harry.x, harry.z], step: step)
        let view = StalkerView(
            point: harry, yaw: replay.facing, lead: foresight.lead, noise: now < replay.hush ? replay.noise : 0,
            light: replay.light, alive: true, protected: replay.protected, held: false,
            struck: caught.map { now - $0 < replay.frees } ?? false,
            step: step)

        var cries = health.receive(&stalker, at: p, player: harry, delta: step.delta) ? 1 : 0
        if cries > 0 { voice?.request(.hurt, random: &random) }
        let free = !stalker.caught
        let grip = control(view, targeted: now < replay.aimed, cries: &cries)
        if free && stalker.caught { voice?.request(.grab, random: &random) }
        let pool = cries >> 4
        var drained = 0
        switch grip {
        case .caught:
            caught = now
            cries |= 8
        case .drained(let amount): drained = amount
        case nil: break
        }

        let offset = stalker.travel(delta: step.delta, gravity: (step.delta * 40141) >> 12)
        p = stalker.integrate(at: p, move: CombatMove(offset: offset, height: 0, material: 1))
        stalker.clock.advance(delta: step.delta, speed: stalker.speed, assets: assets)

        stalker.watch(view, from: p)
        let strike = slash()
        let points = strike?.points.count ?? 0
        for _ in 0..<points { drained += strike?.damage(random: &random) ?? 0 }
        fit()
        let splashes = strike?.bleeds == true ? points : 0
        let harm = [drained, splashes, splashes * StalkerSwipe.attack.bloodSize]
        guard voice != nil else { return row(cries: cries) + harm + [Int(random.seed)] }

        let sounds = speak(step)
        return sounds + row(cries: pool) + harm + [Int(random.seed)] + voiceRow
    }

    private var voiceRow: [Int] {
        guard let voice, voice.priority > 0 else { return [0, 0] }
        return [voice.priority, voice.time]
    }

    private mutating func speak(_ step: CombatStep) -> [Int] {
        var sounds: [Int] = []
        let p = p
        voice?.update(
            delta: step.delta, unaware: !stalker.aware && stalker.state != .down, random: &random
        ) { sample, volume, _ in
            if case .stop(let cue) = sample {
                sounds.append(-cue.id)
            } else {
                sounds += [sample.id, volume, p.x, p.y, p.z]
            }
        }
        return sounds
    }

    private mutating func control(_ view: StalkerView, targeted: Bool, cries: inout Int) -> StalkerControl.Grip? {
        switch stalker.state {
        case .stagger: stalker.recover(view.step, random: &random)
        case .rise: stalker.rise(view, from: p, assets: assets, random: &random) { false }
        case .down:
            health.lie(
                &stalker, step: view.step, assets: assets, difficulty: replay.difficulty, random: &random)
        case .dead:
            if let pool = health.retire(&stalker, targeted: targeted, delta: view.step.delta) {
                cries |= pool.rawValue << 4
            }
        case .grab:
            return stalker.hold(
                view, from: p, reach: reach, eye: CombatSpace.world(p) + [0, top, 0],
                player: .harry(CombatSpace.world(view.point)), collision: collision, assets: assets, random: &random)
        case .haunt, .chase, .wander, .swipe:
            let probe = WallProbe(walls: [], from: [p.x, p.z], player: view.spot)
            var voice = voice
            stalker.pursue(
                view, from: p, probe: probe, random: &random, hidden: { false }, onScreen: { true },
                cry: { cry, random in
                    cries |= cry == .notice ? 2 : 4
                    voice?.request(cry, random: &random)
                })
            self.voice = voice
        }
        return nil
    }

    private mutating func slash() -> EnemyStrike? {
        guard stalker.clock.playback.motion == .swipe else {
            swipe = StalkerSwipe()
            return nil
        }

        let pose = Stalker.pose(stalker, at: p, assets: assets)
        return swipe.advance(
            stalker.clock, pose: pose, position: p, reach: reach, eye: CombatSpace.world(p) + [0, top, 0],
            player: .harry(CombatSpace.world(harry)), collision: collision, poll: true, assets: assets)
    }

    private mutating func fit() {
        let hull = StalkerHull(stalker.clock, assets: assets)
        if let shape = hull.shape { top = shape.top }
        switch hull.reach {
        case .fixed(let height): reach = height
        case .aim: if let shape = hull.shape { reach = -Int(shape.aim * 4096) }
        case .unchanged: break
        }
    }

    private func row(cries: Int) -> [Int] {
        let clock = stalker.clock, playback = clock.playback
        let flags = [
            stalker.hostile, stalker.turning, stalker.avoiding, stalker.caught, stalker.rising, stalker.falling,
            stalker.aware, stalker.strolling, stalker.slide != nil, stalker.helpless, stalker.grabbing,
            stalker.attacking, health.amount < 0, health.gone,
        ]
        return [
            stalker.state.rawValue, playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time,
            playback.alpha, playback.key, stalker.yaw, p.x, p.y, p.z, stalker.speed, stalker.fallSpeed,
            stalker.slide ?? 0, stalker.target.x, stalker.target.y, stalker.heading, stalker.wait, stalker.unseen,
            clock.origin, clock.entry, health.amount, health.cap, health.strain,
            flags.enumerated().reduce(0) { $1.element ? $0 | 1 << $1.offset : $0 }, health.rest, cries,
        ]
    }
}

@Test(.needsDisc)
func combatStalkerDamage() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0xd03f5808, 0xbc9b31bf, 0x98e20ef9, 0x1feed310, 0x8ba73509, 0xfb506ca2, 0xc9a71df9, 0x130eedcc,
            0xc3394de6, 0x5a6254eb, 0x23fb7047, 0x32d1cb0e, 0x219c7764, 0x4aacc844, 0xf99de31a, 0x1425e0bf,
            0x7cd6b5d6, 0xbb5e08ca, 0x4984a023, 0xa2a68fae, 0x5de2cc50, 0x6334d641, 0x94a3c3fb, 0x5be24f93,
            0xcca9b1e2, 0xf347e32d, 0x4acf283f, 0xb569cf92, 0x358081c6, 0x6d149417, 0x794add7b, 0x201dae9e,
            0x45b78af1, 0xd688d16e,
        ],
        120: [
            0xee6d86d9, 0xeb9e97eb, 0x6c3c1b34, 0xfa87859e, 0x6f8d6c18, 0xba3d3e53, 0x98cf59ce, 0x945adca3,
            0x26929165, 0xdd8af3c0, 0xde3876ae, 0x4a11adf1, 0x2df87bd5, 0x857dddf1, 0x93bf7486, 0x2bc68edc,
            0x63fc3d6e, 0x39227388, 0x9ea43a46, 0xdd43023e, 0xe093b255, 0x2418da3c, 0xc6c06c49, 0xa1b4726d,
            0x0be90f67, 0x6a7d5675, 0x6e00937d, 0xf9392fa7, 0xde1b64d1, 0xd9af7904, 0x6bc72a77, 0xa73b53a3,
            0x3d4e2418, 0xbd8aa989,
        ],
    ]
    var tally = HitTally()
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == HitReplay.cases.count)
        for (i, q) in HitReplay.cases.enumerated() {
            tally.check = 0
            q.run(seed: 1514 + i, hz: hz, assets: assets, collision: collision, tally: &tally)
            #expect(tally.check == checks[i], "Path \(i) at \(hz) Hz")
        }
    }
    #expect(tally.updates == 57241 && tally.removed == 12)
}

@Test(.needsDisc)
func combatStalkerDamageGrid() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0x423280c9, 0xa0cf28d9, 0x4818574f, 0x28c3fa84, 0x89a45ba2, 0x3e0b7a9a, 0x5ab5b968, 0x6f7b317a,
            0x6f468daa, 0x7a0598b9, 0x9b2d38e5, 0x7a28aa72, 0xdc063ceb, 0x1a28a050, 0xbd791cab, 0x1d5cdfdb,
            0x897badf1, 0x6f0da541, 0x64208c45, 0xda60b235, 0x8cb33bd4, 0x3948f55a, 0xe8159aef, 0x5634215f,
            0x21937113, 0x9cd76ef5, 0x857431b9, 0xcc23caa7, 0x34cbc271, 0xe72dd8d2, 0xeb04f761, 0xaf9b86e2,
            0x92de06d5,
        ],
        120: [
            0x93adf454, 0x29f4bb01, 0xae3fbc9d, 0x5588a55f, 0x54ed873c, 0x0e5e56ec, 0x294b2db4, 0xac33a492,
            0x59c1d67a, 0x9049c032, 0x81e307e6, 0x9a69ac2b, 0x08a18b21, 0x941e1522, 0x38aa38b4, 0x1c731986,
            0xf42ebbbd, 0x74fa0791, 0x3ad5055b, 0x5d122826, 0x2412850a, 0xa82ccab1, 0x2d130ae7, 0xf9fc2e42,
            0x5ed2944d, 0xb8ba547b, 0x5a32b9e6, 0x799bc9b1, 0xaed073b6, 0x981bb9c8, 0x5463dc0d, 0x30ebac43,
            0x1e54cb5b,
        ],
    ]
    var tally = HitTally(), paths = 0
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == HitReplay.poses.count)
        for (i, pose) in HitReplay.poses.enumerated() {
            tally.check = 0
            for (n, q) in HitReplay.grid(pose, assets: assets).enumerated() {
                q.run(seed: 1514 + n, hz: hz, assets: assets, collision: collision, tally: &tally)
                paths += 1
            }
            #expect(tally.check == checks[i], "\(pose.motion) at \(hz) Hz")
        }
    }
    #expect(tally.updates == 489520 && paths == 3376 && tally.dead == 812)
}
