import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The paths of HitReplay with sharedFunc_800D7BE8 and sharedFunc_800D7E04
/// instead of a stub, EUR stalker.c 2598–2729 at ae9ba34. The hash takes every
/// sound of an update (cue, volume and the Stalker's position, or the stop)
/// before the row of HitReplay, and its priority and timer after it. The timer
/// counts as zero while the voice is free. The first request of a path stops
/// ID 65535 in the original, which is left out.
private enum VoiceReplay {
    static let spawns: [StalkerControl.Spawn] = [.hunting, .swiping, .strolling, .harmless]

    /// Sixty Stalkers that wander close to Harry and take three hits, each path
    /// 0.04 s later than the one before. This brings a hit into every part of
    /// the other cries.
    static func grid(_ spawn: StalkerControl.Spawn) -> [HitReplay] {
        (0..<60).map { n in
            let lag = 170 * n
            return HitReplay(
                difficulty: [.easy, .normal, .hard][n % 3], spawn: spawn, state: .wander, speed: 0,
                player: [0, 0, n.isMultiple(of: 2) ? 6000 : 2600], facing: n & 4 == 0 ? 2048 : 0, frees: 5000,
                blows: [
                    HitReplay.Blow(at: 1 + lag, .points(10)), HitReplay.Blow(at: 5000 + lag, .points(10)),
                    HitReplay.Blow(at: 9000 + lag, .points(60)),
                ])
        }
    }
}

@Test(.needsDisc)
func combatStalkerVoice() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0x380711f5, 0xd26926e1, 0x1fa695f2, 0x35232e55, 0xfc727715, 0x729b9194, 0x71f7d212, 0x3452b8e9,
            0x9f77fe59, 0x189aec7c, 0xcdc9a444, 0x4368dbcf, 0xec901106, 0x758ea69e, 0x180fde58, 0xc5383dc2,
            0xda5c5279, 0xc03d4f32, 0xefe4b610, 0x8b647f7f, 0xe5cfec6c, 0xf970e645, 0xc63d20d6, 0xf1449696,
            0xed494172, 0x6daa8f8f, 0x4e85ed05, 0x83ff18d0, 0x1edc6fb3, 0x43cb8b5d, 0x596da4de, 0x14901caa,
            0x8991cd55, 0xe618793e,
        ],
        120: [
            0x82217a06, 0xbc7ff6c2, 0xa9a58663, 0xe61c3781, 0x61862f00, 0x9331c4e5, 0x184d8d23, 0x613231f7,
            0x17d4dc72, 0x091bedb3, 0x18b87beb, 0x2840f94c, 0x2fac4220, 0x353e8aa7, 0x72e179e3, 0xa61186a7,
            0x91b8ee15, 0x52c9a6e6, 0xdf7e3820, 0xba21ff7d, 0x952f0588, 0x6b974e12, 0x451418b3, 0x99ea1042,
            0xa198b396, 0x9e50a42b, 0x4df3811e, 0xa2e1ee73, 0xc4f4fc3e, 0x36df3a03, 0x6e01a995, 0x427d665b,
            0x362a8177, 0xc71e290c,
        ],
    ]
    var tally = HitTally()
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == HitReplay.cases.count)
        for (i, q) in HitReplay.cases.enumerated() {
            tally.check = 0
            q.run(seed: 1514 + i, hz: hz, voiced: true, assets: assets, collision: collision, tally: &tally)
            #expect(tally.check == checks[i], "Path \(i) at \(hz) Hz")
        }
    }
}

@Test(.needsDisc)
func combatStalkerVoiceGrid() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0xee4cd973, 0xeb66c0b5, 0xe06804e6, 0x0942706f,
        ],
        120: [
            0x23bb3748, 0x9fecf249, 0xa2aa8748, 0xfb6ed89e,
        ],
    ]
    var tally = HitTally()
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        for (spawn, check) in zip(VoiceReplay.spawns, checks) {
            tally.check = 0
            for (n, q) in VoiceReplay.grid(spawn).enumerated() {
                q.run(seed: 1514 + n, hz: hz, voiced: true, assets: assets, collision: collision, tally: &tally)
            }
            #expect(tally.check == check, "\(spawn) at \(hz) Hz")
        }
    }
}

// stalker.c 2600–2609. The live Stalker wastes a draw on every update while it
// neither knows of Harry nor lies on the ground.
@Test(.needsDisc)
func combatStalkerSilence() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let expected: [(state: StalkerControl.State, aware: Bool, draws: Int)] = [
        (.wander, false, 1), (.chase, false, 1), (.rise, false, 1), (.wander, true, 0), (.down, false, 0),
        (.down, true, 0),
    ]
    for q in expected {
        var stalker = Stalker(at: .zero, yaw: 0, spawn: .hunting, difficulty: .normal, assets: assets)
        var random = CombatRandom(seed: 1514, recording: true), sounds = 0
        stalker.state.state = q.state
        stalker.state.aware = q.aware
        stalker.cry(delta: 34, random: &random) { _, _, _ in sounds += 1 }
        #expect(random.draws?.count == q.draws && sounds == 0, "\(q.state), aware: \(q.aware)")
    }
}

// Regression of the wiring. Each cry of the live pair follows what it is about
// within the time that the source allows, at half volume from that Stalker.
@Test(.needsDisc, arguments: [false, true])
func combatStalkerSounds(_ armed: Bool) throws {
    let disc = try TestDisc.library()
    var world = try World(map: disc.map(.opening, loadStory: false), combatAssets: CombatAssets(disc))
    world.reset(combatRules: CombatRules(difficulty: .hard, opponents: .stalkers))
    if armed {
        world.combatKey(.select(.handgun), down: true)
        world.combatKey(.aim, down: true)
    }

    // Every tick at which each cry got a reason.
    var reasons: [CombatCue: [Int]] = [:], heard: Set<CombatCue> = [], stopped: Set<CombatCue> = []
    var before = world.combat?.enemies.compactMap { $0 as? Stalker } ?? []
    let waits: [CombatCue: ClosedRange<Int>] = [
        .stalkerNotice: 23...62, .stalkerAttack: 35...76, .stalkerGrab: 0...26, .stalkerHurt: 0...26,
    ]
    for tick in 0..<(120 * 12) {
        if armed && tick >= 48 { world.combatKey(.attack, down: (tick / 24).isMultiple(of: 2)) }
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let scene = try #require(world.combat), now = scene.enemies.compactMap { $0 as? Stalker }
        for (old, new) in zip(before, now) {
            if new.state.state == .swipe && old.state.state != .swipe {
                reasons[.stalkerAttack, default: []].append(tick)
            }
            if new.state.caught && !old.state.caught { reasons[.stalkerGrab, default: []].append(tick) }
            if new.state.aware && !old.state.aware { reasons[.stalkerNotice, default: []].append(tick) }
            if new.healthQ12 < old.healthQ12 { reasons[.stalkerHurt, default: []].append(tick) }
        }
        before = now

        for sound in scene.sounds {
            if case .stop(let cue) = sound.sample { stopped.insert(cue) }
            guard case .cue(let cue) = sound.sample, let wait = waits[cue] else { continue }

            heard.insert(cue)
            #expect(sound.gain == 128 && now.contains { $0.position == sound.position })
            #expect(reasons[cue]?.contains { wait.contains(tick - $0) } == true, "\(cue) at \(tick)")
        }
    }
    #expect(heard.contains(armed ? .stalkerHurt : .stalkerGrab) && heard.contains(.stalkerNotice))
    #expect(!stopped.isEmpty)
}
