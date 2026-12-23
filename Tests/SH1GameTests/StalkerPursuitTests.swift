import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// One path of the reference run. Times are Q12 seconds.
///
/// EUR stalker.c, collision/los.c, func_80070320, func_80070360,
/// Chara_MovementUpdate1 and chara/anim.c at ae9ba34, compiled for the host
/// as MAP7_S02 with its PAL animation rows. After Stalker_Init each update
/// runs Stalker_Update for up to 20 s and stops at a grab. Seed 1514 plus
/// the number of the case. Stubs: WallProbe's walls, the camera check, a
/// sweep that always misses, sound and blood, so their random draws are
/// absent. Rounded sine and arctangent, floored square root. At 120 Hz the
/// samples of Harry's path, the fixed-chance rolls and the choice of an
/// attack run on the PAL poll only. At 25 Hz that edit changes nothing.
private struct PursuitReplay {
    var light = StalkerView.Light.day
    var spawn = StalkerControl.Spawn.hunting
    var yaw: Int
    /// Harry walks back and forth from here, two seconds each way.
    var player: SIMD3<Int>
    var facing = 0, heading = 0, speed = 0
    /// Radius of a circle to walk instead, with `speed` in angle units.
    var orbit = 0
    var noise = 0
    var guarded = 0  // his protection ends
    var held = 0  // another enemy lets him go
    var dies = Int.max
    var leaves = Int.max  // he appears 49 m further up Z
    var drop = Int.max  // the ground is 0.37 m lower beyond this Z
    var shown = Int.max  // the Stalker leaves the screen
    var walls: [WallProbe.Wall] = []

    static let cases = [
        Self(yaw: 300, player: [0, 0, 60000], shown: 0),
        Self(yaw: 0, player: [0, 0, 24000], facing: 2048, held: .max),
        Self(yaw: 2048, player: [300, 0, 20000], facing: 2048, heading: 1024, speed: 6000, held: .max),
        Self(spawn: .swiping, yaw: 100, player: [0, 0, 26000], facing: 2048, speed: 600, orbit: 9000),
        Self(
            spawn: .swiping, yaw: -900, player: [9000, 0, 20000], facing: 100, heading: 700, speed: 5000, noise: 64,
            walls: [(12000, -4000...9000)]),
        Self(yaw: 60, player: [500, 0, 45000], heading: 512, speed: 9000, held: .max, shown: 0),
        Self(yaw: 0, player: [0, 0, 30000], facing: 2048, held: .max, walls: [(15000, -9000...9000)]),
        Self(
            yaw: 500, player: [0, 0, 30000], facing: 2048, noise: 40, held: .max, shown: 0,
            walls: [(15000, -60000...60000), (-7000, -60000...60000)]),
        Self(yaw: 0, player: [0, 0, 14000], facing: 2048, guarded: 30 * 4096, held: .max),
        Self(yaw: 0, player: [0, 0, 14000], facing: 2048, held: .max, dies: 8 * 4096),
        Self(yaw: 0, player: [0, 1500, 20000], facing: 2048, drop: 11000),
        Self(yaw: 0, player: [0, 0, 16000], facing: 2048, held: .max, leaves: 7 * 4096, shown: 9 * 4096),
        Self(
            spawn: .harmless, yaw: 900, player: [0, 0, 12000], heading: 300, speed: 3000, noise: 40,
            walls: [(6000, -9000...9000)]),
        Self(spawn: .strolling, yaw: 200, player: [0, 0, 9000], heading: 1024, speed: 2000, held: .max),
        Self(
            spawn: .strolling, yaw: 200, player: [0, 0, 40000], heading: 1024, speed: 2000,
            walls: [(3000, -9000...9000)]),
        Self(light: .lamp, yaw: 1800, player: [0, 0, 50000], held: .max),
        Self(
            light: .lamp, spawn: .swiping, yaw: -300, player: [6000, 0, 34000], facing: 1500, heading: 300, speed: 700,
            orbit: 7000, noise: 10, shown: 0, walls: [(20000, -9000...3000)]),
        Self(light: .lamp, yaw: 0, player: [0, 0, 18000], facing: 2048, leaves: 8 * 4096, shown: 0),
        Self(light: .dark, yaw: 0, player: [0, 0, 3000], facing: 2048, held: .max),
        Self(light: .dark, yaw: 1500, player: [0, 0, 9000], heading: 1024, speed: 4000, noise: 60, held: .max),
        Self(light: .dark, spawn: .swiping, yaw: 700, player: [3000, 0, 5000], speed: 900, orbit: 3000, noise: 20),
        Self(
            light: .dark, spawn: .harmless, yaw: 0, player: [0, 0, 2000],
            walls: [(4000, -60000...60000), (-4000, -60000...60000)]),
        Self(spawn: .swiping, yaw: 0, player: [0, -2000, 16000], facing: 2048),
        Self(yaw: 0, player: [0, 0, 14000]),
        Self(yaw: 0, player: [0, 0, 14000], facing: 2048, guarded: 30 * 4096),
        Self(
            yaw: 500, player: [0, 0, 20000], facing: 2048, noise: 250,
            walls: [(100, -90000...90000), (-100, -90000...90000)]),
        Self(
            yaw: 0, player: [0, 0, 50000], facing: 2048, noise: 250, held: .max, shown: 0,
            walls: [(20000, -9000...9000)]),
    ]

    func run(_ index: Int, hz: Int, assets: StalkerAssets) -> UInt32 {
        var random = CombatRandom(seed: UInt32(1514 + index))
        var stalker = StalkerControl(yaw: yaw, spawn: spawn, assets: assets)
        var foresight = StalkerForesight()
        var p = SIMD3<Int>.zero, phase = 0, elapsed = 0
        var check: UInt32 = 0

        for tick in 0..<(hz * 20) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            elapsed += dt
            let poll = phase >= hz
            let harry = position(at: now)
            if poll {
                phase -= hz
                foresight.observe([harry.x, harry.z], elapsed: elapsed)
                elapsed = 0
            }

            let probe = WallProbe(walls: walls, from: [p.x, p.z], player: [harry.x, harry.z])
            let view = StalkerView(
                point: harry, yaw: facing, lead: foresight.lead, noise: noise, light: light, alive: now < dies,
                protected: now < guarded, held: now < held, step: CombatStep(delta: dt, control: poll ? 164 : 0))
            var noticed = 0, attacked = 0
            stalker.pursue(
                view, from: p, probe: probe, random: &random,
                hidden: { probe.crosses(probe.player &- probe.from) }, onScreen: { now < shown },
                cry: { if $0 == .notice { noticed += 1 } else { attacked += 1 } })

            var offset = stalker.travel(delta: dt, gravity: (dt * 40141) >> 12)
            if probe.crosses([offset.x, offset.z]) { offset.z = 0 }
            let move = CombatMove(offset: offset, height: p.z + offset.z > drop ? 1500 : 0, material: 1)
            p = stalker.integrate(at: p, move: move)
            stalker.clock.advance(delta: dt, speed: stalker.speed, assets: assets)

            let row =
                Self.row(stalker, at: p)
                + [noticed, attacked, foresight.lead.x, foresight.lead.y, Int(random.seed)]
            for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            if stalker.state == .grab { break }
        }

        return check
    }

    private static func row(_ stalker: StalkerControl, at p: SIMD3<Int>) -> [Int] {
        let clock = stalker.clock, playback = clock.playback
        let flags = [
            stalker.hostile, stalker.turning, stalker.avoiding, stalker.falling, stalker.aware, stalker.strolling,
            stalker.attacking && stalker.state != .grab,
        ]
        let row = [
            stalker.state.rawValue, playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time,
            playback.alpha, playback.key, stalker.yaw, p.x, p.y, p.z, stalker.speed, stalker.fallSpeed,
            stalker.target.x, stalker.target.y, stalker.heading, stalker.wait, stalker.unseen, clock.origin,
            clock.entry,
        ]
        return row + flags.map { $0 ? 1 : 0 }
    }

    private func position(at now: Int) -> SIMD3<Int> {
        let time = now % 16384
        var distance = (speed * (time > 8192 ? 16384 - time : time)) >> 12, angle = heading
        if orbit > 0 {
            distance = orbit
            angle += (now * speed) >> 12
        }
        let step = GroanerMovement.offset(distance, along: angle)
        return player &+ [step.x, 0, step.y + (now >= leaves ? 200000 : 0)]
    }
}

@Test(.needsDisc)
func combatStalkerPursuit() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let expected: [Int: [UInt32]] = [
        25: [
            0x2ea3c897, 0x13fcf0e9, 0x1a6c005e, 0xa1df6356, 0x6d5c1242, 0xf9654fa7,
            0x74be5f64, 0x9aa6de1b, 0xa3d27bf7, 0x7f92dba7, 0x42c68643, 0x76fe9d8c,
            0xc93d15a1, 0x394990cd, 0x12579b91, 0xc4dd9ac0, 0x3acfa119, 0x890b4c8e,
            0x2fbf6403, 0x4e3c2337, 0x3151b7aa, 0xd93e7b2f, 0xa35d0865, 0xb9acea55,
            0x105c13ce, 0x7fd9d159, 0x5f7f44e2,
        ],
        120: [
            0x3da78f5a, 0x77c0eeed, 0xd242a244, 0x10dad0d2, 0xdc35fc3a, 0x8ee62940,
            0x67a0b508, 0x40a13fce, 0xe0244b44, 0x8d8a46d6, 0x7ce05943, 0xade82ceb,
            0x190f3bce, 0xf712dc38, 0xbc68e974, 0x37e40f12, 0x7e15a512, 0xbbc66dd4,
            0x2a3fb814, 0x1517788d, 0x66b5ed6d, 0xb55e26ce, 0x9614e854, 0xc9af635d,
            0x7ef74ec3, 0x33c9d3f9, 0xf0d8601d,
        ],
    ]
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == PursuitReplay.cases.count)
        for (i, q) in PursuitReplay.cases.enumerated() {
            #expect(q.run(i, hz: hz, assets: assets) == checks[i], "Pursuit \(i) at \(hz) Hz")
        }
    }
}

// func_8006FD90 and func_80070360 constants from Stalker_Control_3 and
// Stalker_Control_4. Distances round down to 64 Q12 units first.
@Test(.needsDisc)
func combatStalkerSenses() throws {
    let assets = try StalkerAssets(TestDisc.library())
    func notices(
        _ state: StalkerControl.State, _ distance: Int, light: StalkerView.Light = .day, yaw: Int = 0,
        noise: Int = 0, hidden: Bool = false
    ) -> Bool {
        var stalker = StalkerControl(yaw: yaw, spawn: .hunting, assets: assets)
        stalker.state = state
        let view = StalkerView(
            point: [0, 0, distance], yaw: 0, lead: .zero, noise: noise, light: light, alive: true, protected: false,
            held: false, step: CombatStep(delta: 164, control: 164))
        let probe = WallProbe(walls: [], from: .zero, player: [0, distance])
        var random = CombatRandom()
        stalker.pursue(
            view, from: .zero, probe: probe, random: &random, hidden: { hidden }, onScreen: { true }, cry: { _ in })
        return stalker.aware
    }

    // The last distance that is seen ahead, to the side and behind.
    let sights: [(StalkerControl.State, StalkerView.Light, [Int])] = [
        (.chase, .day, [61440, 46080, 30720]), (.wander, .day, [61440, 46080, 30720]),
        (.chase, .lamp, [65536, 49152, 32768]), (.wander, .lamp, [65536, 65536, 65536]),
        (.chase, .dark, [3264, 1984, 1600]), (.wander, .dark, [3264, 1984, 1600]),
    ]
    for (state, light, limits) in sights {
        for (yaw, limit) in zip([0, 1024, 2048], limits) {
            #expect(notices(state, limit, light: light, yaw: yaw), "\(state), \(light), \(yaw)")
            #expect(!notices(state, limit + 64, light: light, yaw: yaw), "\(state), \(light), \(yaw)")
            #expect(!notices(state, limit, light: light, yaw: yaw, hidden: true))
        }
    }

    // Harry's noise reaches through a wall, 4 m or 3.2 m at 64.
    for (state, limit) in [(StalkerControl.State.chase, 16384), (.wander, 13056)] {
        #expect(notices(state, limit - 64, noise: 64, hidden: true))
        #expect(!notices(state, limit, noise: 64, hidden: true))
    }
}

// The attack conditions at the end of Stalker_Control_3. A step of zero
// length keeps the turn that the Stalker starts with.
@Test(.needsDisc)
func combatStalkerStrike() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let seed = try #require(seed(where: { $0 & 3 != 0 }))
    func strikes(
        _ distance: Int, yaw: Int = 0, height: Int = 0, facing: Int = 0, held: Bool = false, alive: Bool = true,
        protected: Bool = false
    ) -> StalkerControl {
        var stalker = StalkerControl(yaw: yaw, spawn: .hunting, assets: assets)
        stalker.state = .chase
        let view = StalkerView(
            point: [0, height, distance], yaw: facing, lead: .zero, noise: 0, light: .day, alive: alive,
            protected: protected, held: held, step: CombatStep(delta: 0, control: 164))
        let probe = WallProbe(walls: [], from: .zero, player: [0, distance])
        var random = CombatRandom(seed: seed)
        stalker.pursue(
            view, from: .zero, probe: probe, random: &random, hidden: { false }, onScreen: { true }, cry: { _ in })
        return stalker
    }

    // A grab reaches from 0.5 m to 1 m and 60 degrees to either side.
    #expect(strikes(2112).state == .grab && strikes(4032).state == .grab)
    #expect(strikes(2048).state == .wander && strikes(4096).state == .chase)
    #expect(strikes(3200, yaw: 681).state == .grab && strikes(3200, yaw: 682).state == .chase)
    #expect(strikes(3200, yaw: -681).state == .grab && strikes(3200, yaw: -682).state == .chase)
    #expect(strikes(3200, facing: 1024).clock.playback.motion == .grabBehind)
    #expect(strikes(3200, facing: 1025).clock.playback.motion == .grabFront)

    // While another enemy holds Harry, or 0.3 m higher, it swipes at 0.7 m
    // to 0.9 m and 90 degrees.
    #expect(strikes(3200, height: 1228).state == .grab && strikes(3200, height: 1229).state == .swipe)
    #expect(strikes(2880, held: true).state == .swipe && strikes(3648, held: true).state == .swipe)
    #expect(strikes(2816, held: true).state == .wander && strikes(3712, held: true).state == .chase)
    #expect(strikes(3200, yaw: 1023, held: true).state == .swipe)
    #expect(strikes(3200, yaw: 1024, held: true).state == .chase)

    // Nobody attacks Harry when he is dead or protected.
    for held in [false, true] {
        #expect(strikes(3200, held: held, alive: false).state == .chase)
        #expect(strikes(3200, held: held, protected: true).state == .chase)
        #expect(strikes(2816, held: held, protected: true).state == .wander)
    }
}

// The end of Stalker_Control_3. The Stalker returns to wandering at an empty
// spot when Harry is twice as far as it sees.
@Test(.needsDisc)
func combatStalkerSurrender() throws {
    let assets = try StalkerAssets(TestDisc.library())
    func surrenders(_ distance: Int, spot: Int = 0, light: StalkerView.Light) -> Bool {
        var stalker = StalkerControl(at: [spot, 0], yaw: 0, spawn: .hunting, assets: assets)
        stalker.state = .chase
        let view = StalkerView(
            point: [0, 0, distance], yaw: 0, lead: .zero, noise: 0, light: light, alive: true, protected: false,
            held: false, step: CombatStep(delta: 164, control: 164))
        let probe = WallProbe(walls: [], from: .zero, player: [0, distance])
        var random = CombatRandom()
        stalker.pursue(
            view, from: .zero, probe: probe, random: &random, hidden: { true }, onScreen: { true }, cry: { _ in })
        return stalker.state == .wander
    }

    // The last distance to Harry that it still follows, and the first
    // distance to the spot that it still walks to.
    let limits: [(StalkerView.Light, Int, Int)] = [(.day, 122880, 11264), (.lamp, 131072, 12288), (.dark, 6528, 2496)]
    for (light, far, near) in limits {
        #expect(!surrenders(far, light: light) && surrenders(far + 64, light: light))
        #expect(surrenders(far + 64, spot: near - 64, light: light) && !surrenders(far + 64, spot: near, light: light))
    }
}

// Rng_GenerateUInt(0, 511) in Stalker_Control_3 and Rng_GenerateInt(0,
// 4095) in Stalker_Control_4, or 1.2 s without a trace of Harry.
@Test(.needsDisc)
func combatStalkerMemory() throws {
    let assets = try StalkerAssets(TestDisc.library())
    for (state, chance) in [(StalkerControl.State.chase, 512), (.wander, 4096)] {
        func remembers(seed: UInt32, unseen: Int = 0, poll: Bool = true) -> Bool {
            // A harmless Stalker that already turns draws nothing else.
            var stalker = StalkerControl(yaw: 0, spawn: .harmless, assets: assets)
            stalker.state = state
            stalker.aware = true
            stalker.turning = true
            stalker.unseen = unseen
            let view = StalkerView(
                point: [0, 0, 40000], yaw: 0, lead: .zero, noise: 0, light: .day, alive: true, protected: true,
                held: true, step: CombatStep(delta: 164, control: poll ? 164 : 0))
            let probe = WallProbe(walls: [], from: .zero, player: [0, 40000])
            var random = CombatRandom(seed: seed)
            stalker.pursue(
                view, from: .zero, probe: probe, random: &random, hidden: { true }, onScreen: { true },
                cry: { _ in })
            return stalker.aware
        }

        let lucky = try #require(seed(where: { $0 % chance == 0 }))
        let near = try #require(seed(where: { $0 % chance == chance / 2 }))
        #expect(!remembers(seed: lucky) && remembers(seed: near))
        #expect(remembers(seed: lucky, poll: false))
        #expect(remembers(seed: near, unseen: 4915 - 164) && !remembers(seed: near, unseen: 4916 - 164))
    }
}

/// The first seed whose next draw passes.
private func seed(where passes: (Int) -> Bool) -> UInt32? {
    (1...100_000).first { seed in
        var random = CombatRandom(seed: seed)
        return passes(random.rand16(.decision))
    }
}
