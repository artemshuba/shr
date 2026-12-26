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
            0x991ec1b5, 0x338a26e1, 0xa5bb3ad6, 0xe846ca3b, 0x656469f6, 0x4bc75bb7, 0xa4197ab4, 0x3452b8e9,
            0x9c7c1c3e, 0x85507096, 0xcdc9a444, 0x4368dbcf, 0xec901106, 0x758ea69e, 0x180fde58, 0x3df06d82,
            0xda5c5279, 0x89b82b75, 0xdeaf02a3, 0xb6b396ff, 0xc72f1069, 0x41f99fe1, 0xd0b26902, 0x498aa2ba,
            0xed494172, 0x3380158f, 0x4e85ed05, 0x4e29c8d0, 0x1edc6fb3, 0xdcd22f98, 0x69d12a5e, 0x14901caa,
            0x8991cd55, 0xe618793e,
        ],
        120: [
            0xfe5f98d8, 0x2fd6c1ec, 0x1a2c107f, 0xe826597b, 0xa6d0a945, 0x929679ee, 0xad47d5be, 0x613231f7,
            0x85877487, 0x8c00d783, 0x18b87beb, 0x2840f94c, 0x2fac4220, 0x353e8aa7, 0x72e179e3, 0x798a6845,
            0x91b8ee15, 0xccea0645, 0x69164161, 0x4ec23d06, 0x7a4637c7, 0xde00e6ab, 0xff3e6089, 0x8f0bdef2,
            0xa198b396, 0xa042bc2b, 0x4df3811e, 0xca011457, 0xc4f4fc3e, 0xdc9278b6, 0x03b7652f, 0x427d665b,
            0x362a8177, 0xce5a7eb8,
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
            0xa30dd386, 0x9d0b2ea8, 0x51df99c0, 0x2432f836,
        ],
        120: [
            0x117467fd, 0x1eb3d5c8, 0x50f7b7fd, 0x294b39f1,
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
    var world = try World(map: TestDisc.map(.opening, loadStory: false), combatAssets: TestDisc.combatAssets())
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
