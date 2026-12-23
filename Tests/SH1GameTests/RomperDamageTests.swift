import Foundation
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Level ground without walls. Harry stops a ray that ends within 0.3 m.
private struct OpenProbe: PursuitProbe {
    let from, player: SIMD2<Int>

    func blocked(_ step: SIMD2<Int>) -> Bool {
        let d = from &+ step &- player
        return d.x * d.x + d.y * d.y < 1228 * 1228
    }

    func wall(before player: SIMD2<Int>) -> Bool { false }
}

/// One JACK in the pose the hit finds him in. Times are Q12 seconds.
///
/// EUR romper.c, collision/los.c, func_80070360, Savegame_EnemyStateUpdate
/// and chara/anim.c at ae9ba34, compiled for the host with PAL MAP2_S02 rows
/// and drive tables. Romper_Init draws the health, then the pose is set and
/// Romper_Update runs for eight seconds. Seed 1514, daylight, Harry stands
/// still. Stubs: a sweep that always misses, sound, blood and hulls, so
/// their random draws are absent. Damage is added before the update. At
/// 120 Hz the floor roll waits for the PAL poll with the fixed-chance rolls.
private struct DamageReplay {
    enum Hit {
        case points(Int)
        case leave(Int)  // exactly this much Q12 health
    }

    var difficulty = CombatDifficulty.normal
    var yaw = 100
    var control = RomperControl.State.chase
    var motion = RomperMotion.run
    var linking = false
    var key: Int
    var speed = 5000, fall = 0, height = 0
    var player = 20000  // ahead on Z
    var aimed = 0  // Harry keeps his aim until then
    var hole = Int.max  // no floor beyond this Z
    var above = false  // JACK is on top of Harry
    var hits: [(at: Int, hit: Hit)] = [(1, .points(20))]

    static let cases = [
        // Each part of the run stride.
        Self(key: 109), Self(key: 111), Self(key: 117), Self(key: 122), Self(key: 128),
        Self(linking: true, key: 135),
        // Walk, crouch, creep and the end of a release.
        Self(yaw: -200, control: .wander, motion: .walk, key: 147, speed: 3000, player: 90000),
        Self(
            yaw: -200, control: .wander, motion: .walk, key: 151, speed: 3000, player: 90000,
            hits: [(1, .points(20)), (8192, .points(20)), (16384, .points(20))]),
        Self(yaw: -200, control: .wander, motion: .walk, key: 158, speed: 3000, player: 90000),
        Self(yaw: -200, control: .wander, motion: .walk, linking: true, key: 100, speed: 3000, player: 90000),
        Self(yaw: 900, control: .crouch, motion: .crouch, key: 103, speed: 0, player: 90000),
        Self(difficulty: .hard, yaw: 900, control: .creep, motion: .creep, key: 140, speed: 6000, player: 15000),
        Self(yaw: 900, control: .release, motion: .crouch, key: 103, speed: 0, player: 15000),
        // A missed jump, a jump and a release go on.
        Self(yaw: 0, control: .leap, motion: .miss, key: 17, speed: 4000),
        Self(yaw: 0, control: .leap, motion: .leap, key: 3, speed: 9000, fall: -6000, height: -300, player: 9000),
        Self(yaw: 0, control: .release, motion: .release, key: 70, speed: 0),
        // One unit above the limit, on it, and the higher limit of Hard.
        Self(key: 117, hits: [(1, .leave(200 * 4096 + 1))]),
        Self(difficulty: .easy, key: 117, hits: [(1, .leave(200 * 4096))]),
        Self(difficulty: .hard, key: 117, hits: [(1, .leave(400 * 4096 + 1))]),
        Self(
            difficulty: .hard, key: 117, aimed: 4 * 4096,
            hits: [(1, .leave(400 * 4096)), (12288, .points(50)), (14336, .points(1000))]),
        // Hit again while he falls and lies, finished, held by the aim.
        Self(
            yaw: 700, control: .wander, motion: .walk, key: 151, speed: 3000, aimed: 5 * 4096,
            hits: [(1000, .points(300)), (2200, .points(20)), (9000, .points(20)), (12000, .points(1000))]),
        // Killed on the run, in the air and by a second hit during the fall.
        Self(key: 122, speed: 9000, hits: [(1, .points(2000))]),
        Self(
            yaw: 0, control: .leap, motion: .leap, key: 4, speed: 9000, fall: -9000, height: -900,
            hits: [(1, .points(2000))]),
        Self(difficulty: .hard, key: 122, speed: 9000, aimed: 3 * 4096, hits: [(1, .leave(4096)), (900, .points(20))]),
        // On top of Harry a light hit changes nothing.
        Self(
            yaw: 300, control: .pin, motion: .land, linking: true, key: 5, height: -300, player: 0, above: true,
            hits: [(1, .points(20)), (4096, .points(2000))]),
        // Over the edge without a floor.
        Self(yaw: 0, key: 117, player: 40000, hole: 3000, hits: []),
    ]

    func run(hz: Int, assets: RomperAssets) -> UInt32 {
        var random = CombatRandom()
        var health = RomperHealth(difficulty, random: &random)
        var check = UInt32(health.amount)
        var jack = start(assets)
        var p = SIMD3(0, height, 0), phase = 0, next = 0, spills = 0

        for tick in 0..<(hz * 8) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            while next < hits.count && now + 1 >= hits[next].at {
                switch hits[next].hit {
                case .points(let n): health.hit(n * 4096)
                case .leave(let n): health.hit(health.amount - n)
                }
                next += 1
            }

            let view = RomperView(
                player: RomperTarget(point: [0, 0, player]), noise: 0, difficulty: difficulty,
                canLeap: true, step: CombatStep(delta: dt, control: poll ? 164 : 0))
            if poll { health.fall(to: p.y, floor: ground(at: p.z), random: &random) }
            health.receive(&jack, player: [0, player], difficulty: difficulty)
            var attacks = 0, drained = 0
            switch jack.control {
            case .leap: attacks = jack.leap(from: p, to: view.player, delta: dt) == nil ? 0 : 1
            case .recoil: jack.recoil(delta: dt, assets: assets)
            case .tumble: health.tumble(&jack, delta: dt, assets: assets, difficulty: difficulty, random: &random)
            case .retire:
                let facing = jack.yaw
                health.retire(&jack, at: p, targeted: now < aimed, random: &random) { layout, point, yaw, _ in
                    #expect(layout == .romper && point == p && yaw == facing)
                    spills += 1
                }
            case .pin: drained = jack.pin(at: p, holding: true, delta: dt, random: &random)?.damage ?? 0
            case .release: if poll { jack.release(random: &random) }
            default:
                let probe = OpenProbe(from: [p.x, p.z], player: [0, player])
                jack.pursue(view, from: p, probe: probe, assets: assets, random: &random) { false }
            }

            let offset = jack.travel(delta: dt, gravity: (dt * 40141) >> 12)
            var move = ground(at: p.z + offset.z)
            move.offset = offset
            p = jack.integrate(at: p, move: move, playerHeight: 0, delta: dt)
            jack.animate(delta: dt, assets: assets)

            let clock = jack.clock
            let row = [
                jack.control.rawValue, clock.motion.rawValue * 2 + (clock.active ? 1 : 0), clock.time, clock.alpha,
                clock.key,
                jack.yaw, p.x, p.y, p.z, jack.speed, jack.fallSpeed, jack.drive, jack.phase, jack.entry, jack.heading,
                jack.target.x, jack.target.y, Int(jack.unseen), jack.wait, jack.planned ? 1 : 0,
                jack.cooldown ? 1 : 0, jack.settled ? 1 : 0, jack.locked ? 1 : 0, jack.locked ? 3 : 0, jack.twist,
                jack.detected ? 1 : 0, attacks, health.amount, health.damage, health.down ? 1 : 0, spills, drained,
                Int(random.seed),
            ]
            for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
        }

        return check
    }

    private func start(_ assets: RomperAssets) -> RomperControl {
        var jack = RomperControl(yaw: yaw, assets: assets)
        jack.control = control
        jack.clock = RomperPlayback(motion, tracks: assets.tracks, key: key)
        if linking { jack.clock.link(motion) }
        jack.speed = speed
        jack.fallSpeed = fall
        // The jump took the group and has not cooled down.
        jack.locked = [.leap, .pin, .release].contains(control)
        jack.cooldown = jack.locked
        jack.abovePlayer = above
        return jack
    }

    private func ground(at z: Int) -> CombatMove {
        z > hole
            ? CombatMove(offset: .zero, height: 200000, material: 12)
            : CombatMove(offset: .zero, height: 0, material: 1)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperDamage() throws {
    let assets = try RomperAssets(romperDisc())
    let expected: [Int: [UInt32]] = [
        25: [
            0x3c9bd0e7, 0x02aaeceb, 0x744b3ede, 0xd881f772, 0x08269747, 0x38314c27, 0x968885e3,
            0xf41c8f25, 0x4fbdeb43, 0x0ad2ec03, 0xdd55340e, 0x925eb8b1, 0x308fbcca, 0xc5f74448,
            0x8e1fb3ff, 0x3bd51231, 0x9459c35e, 0xb033618b, 0x1aa1da30, 0xef3b3318, 0x73033ddd,
            0xdcbeab59, 0x3dcf1ecc, 0x560b6db7, 0x4eccce97, 0xea5397fa,
        ],
        120: [
            0xcde3e9e4, 0x4517368f, 0xa4784a09, 0xf69711c2, 0xbd685824, 0x9c633d64, 0xef5a574c,
            0xd3f2e72e, 0x292dbf8c, 0x83ea540c, 0xeeccc47b, 0x02edc47c, 0xecd70d55, 0xd4d90d28,
            0xe56489ae, 0xa0baafa4, 0xc428c609, 0x3ee65da9, 0x27414edb, 0x98f81d27, 0x0621e8d8,
            0x28cd6b2f, 0x4814f186, 0x883f1cec, 0xea97f2fa, 0xb4e5d01a,
        ],
    ]
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == DamageReplay.cases.count)
        for (i, q) in DamageReplay.cases.enumerated() {
            #expect(q.run(hz: hz, assets: assets) == checks[i], "Hit \(i) at \(hz) Hz")
        }
    }
}

// The assembled actor on a street, with real collision and blood pools.
// This is a regression test of the wiring, not a source comparison.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperDefeat() throws {
    let assets = try RomperAssets(romperDisc())
    let street = try combatStreet()
    for difficulty in CombatDifficulty.allCases {
        var random = CombatRandom(recording: true)
        var jack = Romper(at: [0, 0, -20000], yaw: 0, difficulty: difficulty, assets: assets, random: &random)
        var effects = CombatEffects(), clock = CombatClock(), pools = 0

        // Harry is out of reach behind his protection.
        func run(seconds: Int, targeted: Bool) {
            for _ in 0..<(120 * seconds) {
                let view = RomperView(
                    player: RomperTarget(point: .zero), noise: 0, difficulty: difficulty,
                    canLeap: false, step: clock.next(raw: 34))
                _ = jack.advance(
                    view, harry: .harry(.zero), held: false, collision: street, others: [],
                    targeted: targeted, random: &random
                ) { layout, point, yaw, stream in
                    pools += 1
                    effects.spill(layout, owner: 0, at: point, yaw: yaw, surface: street.bloodSurface, random: &stream)
                }
            }
        }

        // A knockdown is final, but it does not kill him.
        run(seconds: 1, targeted: false)
        #expect(!jack.health.down)
        jack.hit(jack.healthQ12 - 4096)
        run(seconds: 10, targeted: false)
        #expect(jack.healthQ12 == 4096 && jack.health.down && jack.state.clock.motion == .prone)

        // Harry's aim keeps the body solid. The blood does not wait for him.
        jack.hit(4096)
        run(seconds: 3, targeted: true)
        #expect(jack.healthQ12 == 0 && !jack.health.down && pools == 1)
        run(seconds: 1, targeted: false)
        #expect(jack.healthQ12 == -1 && jack.state.clock.motion == .down && pools == 1)
        #expect(effects.activeCount == 2)

        let draws = try #require(random.draws)
        #expect(draws.filter { $0.caller == .enemyState }.count == (difficulty == .hard ? 1 : 0))
    }
}
