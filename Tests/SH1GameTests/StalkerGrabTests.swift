import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Thirty attempts at Harry, one from each key of the walk, up to 3.5 s each.
///
/// EUR stalker.c with Stalker_Control_6, chara/combat.c 104–940 and
/// 1172–1945, chara/anim.c, collision/los.c and view/vw_calc.c at ae9ba34,
/// compiled for the host as MAP7_S02 with the PAL CLD2.ANM, its animation
/// rows and the weapon table. Each update clears the ticked flag, runs
/// Stalker_Update and then Combat_AttackCleanup, like Game_NpcUpdate. Seed
/// 1514 plus seven times the walk key. A path ends on the update that starts a
/// swipe or leaves control 6. Before each update a copy of the Stalker takes
/// 10 damage in sharedFunc_800D3308 to see whether it ignores it. Stubs: flat
/// ground without walls, and sound. Harry's side is an input: he keeps
/// attackReceived until the time he breaks free. Rounded sine and
/// arctangent, floored square root, the SQRT table of the PAL disc. The PAL
/// poll gates what PursuitReplay lists.
private struct GrabReplay {
    static let keys = 477...506
    static let cases = [
        Self(player: [0, 0, 3000], facing: 2048),
        Self(player: [0, 0, 2300]),
        Self(player: [0, 0, 3900], yaw: 200, facing: 2048, frees: 9000),
        Self(player: [0, 0, 3400], yaw: -600, facing: 1000, frees: 5000),
        Self(player: [0, 0, 3000], walk: [0, 2500]),
        Self(player: [0, 0, 3000], walk: [0, 14000]),
        Self(player: [0, 0, 3000], walk: [0, 30000]),
        Self(player: [0, 0, 3200], walk: [4000, 0], facing: 2048, drag: [0, 1500], frees: 7000),
        Self(player: [0, 0, 3200], walk: [-1500, -2500], yaw: 300, facing: -1200, drag: [900, -900]),
        Self(player: [0, 1200, 2900], facing: 2048, frees: 6000),
        Self(player: [0, -1200, 2900], facing: 2048, frees: 6000),
        Self(player: [0, 0, 3000], facing: 2048, dies: 1600),
        Self(player: [0, 0, 3000], dies: 6000),
        Self(player: [0, 0, 3700], walk: [0, 7000], struck: 1100),
        Self(player: [0, 0, 2500], walk: [0, -3500], facing: 2048, drag: [0, 6000]),
        Self(player: [0, 0, 3000], facing: 2048, spawn: .swiping),
        Self(player: [0, 0, 3500], yaw: 100, frees: 3000, spawn: .swiping),
        Self(player: [0, 0, 3000], walk: [0, 7000]),
        Self(player: [0, 0, 3000], walk: [5000, 5000]),
        Self(player: [0, 0, 2600], walk: [9000, -1500]),
        Self(player: [0, 0, 3000], facing: 2048, drag: [5000, 2500], frees: 4000),
        Self(player: [0, 0, 2200], walk: [0, -5000]),
        Self(player: [0, 0, 3700], walk: [0, 7000], facing: 2048),
        Self(player: [0, 0, 3000], facing: 2048, dies: 600),
    ]

    var player: SIMD3<Int>
    /// Harry's native X/Z speed until he is caught.
    var walk = SIMD2<Int>.zero
    var yaw = 0
    var facing = 0
    /// His speed while he is held.
    var drag = SIMD2<Int>.zero
    /// Q12 seconds. He breaks free this long after the catch.
    var dies = Int.max, frees = Int.max
    /// Another enemy hits him and he reacts for 0.2 s.
    var struck: Int?
    var spawn = StalkerControl.Spawn.hunting

    struct Tally: Equatable {
        var check: UInt32 = 0
        var updates = 0, caught = 0, shaken = 0, missed = 0
        var drains = [Int]()
    }

    func run(hz: Int, assets: StalkerAssets, collision: TownCollision, tally: inout Tally) {
        tally.check = 0
        for key in Self.keys { attempt(from: key, hz: hz, assets: assets, collision: collision, tally: &tally) }
    }

    private func attempt(
        from key: Int, hz: Int, assets: StalkerAssets, collision: TownCollision, tally: inout Tally
    ) {
        var random = CombatRandom(seed: UInt32(1514 + key * 7))
        var stalker = StalkerControl(yaw: yaw, spawn: spawn, assets: assets)
        stalker.state = .chase
        stalker.speed = 2000
        stalker.clock = StalkerClock(
            StalkerPlayback(starting: .walk, keys: Self.keys, loops: true, key: key, fraction: 1000))
        var foresight = StalkerForesight()
        var p = SIMD3<Int>.zero, reach = 0, top: Float = 0
        var phase = 0, elapsed = 0, moved = SIMD2<Int>.zero
        var caught: Int?

        for tick in 0..<(hz * 7 / 2) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            elapsed += dt
            let poll = phase >= hz
            if tick > 0 { moved = moved &+ (caught == nil ? walk : drag) &* dt }
            let harry = player &+ [moved.x >> 12, 0, moved.y >> 12]
            if poll {
                phase -= hz
                foresight.observe([harry.x, harry.z], elapsed: elapsed)
                elapsed = 0
            }

            let hit = struck.map { ($0..<$0 + 819).contains(now) } ?? false
            var received = caught.map { now - $0 < frees } ?? hit
            let safe = stalker.invulnerable, entered = received
            let view = StalkerView(
                point: harry, yaw: facing, lead: foresight.lead, noise: 0, light: .day, alive: now < dies,
                protected: false, held: false, struck: received,
                step: CombatStep(delta: dt, control: poll ? 164 : 0))
            var grip: StalkerControl.Grip?
            if stalker.state == .grab {
                grip = stalker.hold(
                    view, from: p, reach: reach, eye: CombatSpace.world(p) + [0, top, 0],
                    player: now < dies ? .harry(CombatSpace.world(harry)) : nil, collision: collision,
                    assets: assets, random: &random)
            } else {
                let probe = WallProbe(walls: [], from: [p.x, p.z], player: [harry.x, harry.z])
                stalker.pursue(
                    view, from: p, probe: probe, random: &random, hidden: { false }, onScreen: { true }, cry: { _ in })
            }
            let offset = stalker.travel(delta: dt, gravity: (dt * 40141) >> 12)
            p = stalker.integrate(at: p, move: CombatMove(offset: offset, height: 0, material: 1))
            stalker.clock.advance(delta: dt, speed: stalker.speed, assets: assets)

            var damage = 0
            switch grip {
            case .caught:
                caught = now
                received = true
                tally.caught += 1
            case .drained(let amount):
                damage = amount
                tally.drains.append(amount)
            case nil: break
            }

            let clock = stalker.clock
            let row = [
                stalker.state.rawValue, clock.playback.motion.rawValue * 2 + (clock.playback.active ? 1 : 0),
                clock.playback.time, stalker.yaw, p.x, p.z, stalker.speed, stalker.grabbing ? 1 : 0,
                stalker.attacking ? 1 : 0, stalker.caught ? 1 : 0, stalker.state == .grab ? stalker.wait : 0,
                safe ? 1 : 0, entered ? 1 : 0, caught != nil && received ? 1 : 0, damage, Int(random.seed),
            ]
            for v in row { tally.check = tally.check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            tally.updates += 1

            if stalker.state == .down {
                if clock.playback.motion == .shakenOff { tally.shaken += 1 } else { tally.missed += 1 }
            }
            if stalker.state == .swipe || stalker.state == .down { return }

            let hull = StalkerHull(clock, assets: assets)
            if let shape = hull.shape { top = shape.top }
            switch hull.reach {
            case .fixed(let height): reach = height
            case .aim: if let shape = hull.shape { reach = -Int(shape.aim * 4096) }
            case .unchanged: break
            }
        }
    }
}

@Test(.needsDisc)
func combatStalkerGrab() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0x7e297728, 0x281f5b0f, 0x794aa8bb, 0xacb20a91, 0x5eae606a, 0xf82965a3,
            0xff1317bd, 0x5892aa6a, 0x8fa47e2a, 0x47cab40f, 0x47cab40f, 0x7e297728,
            0xe994d29a, 0xe6444635, 0x06e04160, 0xc5ee91d7, 0x460bbe35, 0xf82965a3,
            0x93be9818, 0x4ffab954, 0x512cbb9b, 0xdbb4a775, 0x985b6a9b, 0xc26207d9,
        ],
        120: [
            0xc5050987, 0x745492da, 0x2efc9dd5, 0xf811da0f, 0x59c770f5, 0xe8b205e3,
            0x1721e824, 0x1d7793b2, 0x796684bf, 0x978dbb82, 0x978dbb82, 0xc5050987,
            0x15fc5cf9, 0x95c34282, 0xf36a1230, 0xee857a7e, 0x4bd99b7e, 0xe8b205e3,
            0x540fb64f, 0xac359cfd, 0x79f3b1e8, 0xc05d00fd, 0x1d1686fc, 0x78894bcb,
        ],
    ]
    var tally = GrabReplay.Tally()
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == GrabReplay.cases.count)
        for (i, q) in GrabReplay.cases.enumerated() {
            q.run(hz: hz, assets: assets, collision: collision, tally: &tally)
            #expect(tally.check == checks[i], "Grab \(i) at \(hz) Hz")
        }
    }

    // Every hold that Harry breaks ends in shakenOff, and so does a hit by
    // someone else that passed for a catch.
    #expect(tally.updates == 176224)
    #expect(tally.caught == 688 && tally.shaken == 346 && tally.missed == 270)

    // 85 to 116 percent of 12 HP.
    #expect(tally.drains.count == 1452)
    #expect(tally.drains.min() == 41779 && tally.drains.max() == 57016)
}

// Combat_AttackHitLineUpdate and Combat_MeleeHitCheck with weapon record 49:
// 0.2 m to either side of the line and up to 0.6 m ahead, plus Harry's radius
// of 0.23 m.
@Test(.needsDisc)
func combatStalkerGrabReach() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    func lands(_ x: Int, _ z: Int, key: Int = 472, linking: Bool = false) -> Bool {
        var playback = StalkerPlayback(starting: .grabFront, keys: 461...476, loops: false, key: key, fraction: 0)
        if linking { playback.link(.holdFront) }
        var grab = StalkerGrab()
        return grab.lands(
            StalkerClock(playback), position: .zero, reach: -2048, eye: [0, 1, 0], yaw: 0,
            player: .harry(CombatSpace.world([x, 0, z])), collision: collision, assets: assets)
    }

    let width = 819 + 942, length = 2457 + 942
    #expect(lands(width, 2000) && !lands(width + 1, 2000))
    #expect(lands(-width, 2000) && !lands(-width - 1, 2000))
    #expect(lands(0, length) && !lands(0, length + 1))
    #expect(!lands(0, 2000, key: 471) && lands(0, 2000, key: 476))
    #expect(!lands(0, 2000, key: 476, linking: true))
}

// The pull lasts for the update that asked for it.
@Test(.needsDisc)
func combatStalkerPull() throws {
    var stalker = StalkerControl(yaw: 0, spawn: .hunting, assets: try StalkerAssets(TestDisc.library()))
    stalker.pull = [30, -40]
    let first = stalker.travel(delta: 164, gravity: 0), second = stalker.travel(delta: 164, gravity: 0)
    #expect(first == [30, 0, -40] && second == .zero)
}
