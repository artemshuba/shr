import Foundation
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Flat ground with walls along X, the same stand-in the C run uses for
/// Ray_GeomAndCharaTraceGet and Collision_WallDetect. Harry stops a ray
/// that ends within 0.3 m of him.
private struct WallProbe: PursuitProbe {
    typealias Wall = (z: Int, x: ClosedRange<Int>)

    let walls: [Wall]
    let from: SIMD2<Int>
    let player: SIMD2<Int>

    func crosses(_ step: SIMD2<Int>) -> Bool {
        walls.contains { wall in
            let start = from.y - wall.z, end = start + step.y
            return (start < 0) != (end < 0) && wall.x.contains(from.x + step.x * -start / step.y)
        }
    }

    func blocked(_ step: SIMD2<Int>) -> Bool {
        let d = from &+ step &- player
        return crosses(step) || d.x * d.x + d.y * d.y < 1228 * 1228
    }

    func wall(before player: SIMD2<Int>) -> Bool { crosses(player) }
}

/// One path of the reference run. Times are Q12 seconds.
///
/// EUR romper.c, collision/los.c, func_80070360 and chara/anim.c at ae9ba34,
/// compiled for the host with PAL MAP2_S02 rows and drive tables. After
/// Romper_Init each update runs Romper_Update. Seed 1514, daylight. Stubs:
/// WallProbe's walls, a sweep that always misses, sound, blood and hulls,
/// so their random draws are absent. Rounded sine and arctangent, floored
/// square root. At 120 Hz the C drive tables and the fixed-chance rolls in
/// Romper_Control_1 and Romper_ControlWalkForward run on the PAL poll only.
private struct PursuitReplay {
    var difficulty = CombatDifficulty.normal
    var yaw: Int
    var control = RomperControl.State.wander
    /// Harry walks back and forth from here, two seconds each way.
    var player: SIMD3<Int>
    var heading = 0, speed = 0, noise = 0
    var guarded = 0  // his protection ends
    var taken = 0  // another Romper lets the group go
    var dies = Int.max
    var leaves = Int.max  // he appears 49 m further up Z
    var drop = Int.max  // the ground is 0.37 m lower beyond this Z
    var walls: [WallProbe.Wall] = []

    static let cases = [
        Self(yaw: 300, player: [0, 0, 90000], walls: [(9000, -20000...20000), (-7000, -3000...30000)]),
        Self(yaw: 192, player: [0, 0, 24000]),
        Self(yaw: 2048, player: [300, 0, 6500], noise: 200),
        Self(
            difficulty: .easy, yaw: 1900, player: [300, 0, 6500], heading: 1024, speed: 3000, noise: 200,
            walls: [(-5000, -9000...9000)]),
        Self(difficulty: .hard, yaw: -255, player: [-9000, 0, 12000], heading: 1024, speed: 14000, noise: 40),
        Self(
            difficulty: .hard, yaw: 100, player: [-3000, 0, 14000], heading: 700, speed: 9000, noise: 64,
            walls: [(21000, -30000...2000)]),
        Self(yaw: 0, player: [0, 0, 16000], walls: [(12500, -60000...60000)]),
        Self(yaw: 60, player: [500, 0, 15000], guarded: 30 * 4096, walls: [(17000, -9000...9000)]),
        Self(difficulty: .hard, yaw: -40, player: [0, 0, 15000], heading: 2048, speed: 4000, taken: 6 * 4096),
        Self(yaw: -40, player: [900, 0, 18000], heading: 512, speed: 6000, dies: 3 * 4096),
        Self(yaw: 10, player: [0, 1500, 20000], drop: 11000),
        Self(
            difficulty: .hard, yaw: 1000, control: .crouch, player: [2500, 0, 8000], heading: 1500, speed: 5000,
            noise: 20,
            walls: [(6000, 4000...9000)]),
        Self(difficulty: .easy, yaw: -10, player: [0, -6000, 12000]),
        Self(
            yaw: 500, control: .creep, player: [4000, 0, 3000], heading: 100, speed: 2000, noise: 64,
            walls: [(5000, -9000...1000), (-4000, -9000...9000)]),
        Self(yaw: 120, control: .crouch, player: [0, 0, 33000], heading: 2048, speed: 14000),
        Self(yaw: 0, player: [0, 0, 14000], guarded: 30 * 4096, leaves: 2 * 4096),
        Self(yaw: 1024, player: [12000, 0, 0], walls: [(900, -200000...200000), (-900, -200000...200000)]),
        Self(
            difficulty: .hard, yaw: 900, control: .creep, player: [9000, 0, 400], heading: 1024, speed: 6000, noise: 64,
            walls: [(700, -200000...200000), (-500, -200000...200000)]),
    ]

    func run(hz: Int, assets: RomperAssets) -> UInt32 {
        var random = CombatRandom()
        var check = UInt32(RomperHealth(difficulty, random: &random).amount)
        var jack = RomperControl(yaw: yaw, assets: assets)
        jack.control = control
        if control == .crouch { jack.clock = RomperPlayback(.crouch, tracks: assets.tracks) }
        if control == .creep { jack.clock.link(.creep) }
        var p = SIMD3<Int>.zero, phase = 0

        for tick in 0..<(hz * 16) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }

            let harry = target(at: now)
            let probe = WallProbe(walls: walls, from: [p.x, p.z], player: [harry.point.x, harry.point.z])
            let free = now >= guarded && now >= taken && now < dies
            let view = RomperView(
                player: harry, noise: noise, difficulty: difficulty, canLeap: free,
                step: CombatStep(delta: dt, control: poll ? 164 : 0))
            var attacks = 0
            if jack.control == .leap {
                if jack.leap(from: p, to: harry, delta: dt) != nil { attacks = 1 }
            } else {
                jack.pursue(view, from: p, probe: probe, assets: assets, random: &random) {
                    probe.crosses(probe.player &- probe.from)
                }
            }

            var offset = jack.travel(delta: dt, gravity: (dt * 40141) >> 12)
            if probe.crosses([offset.x, offset.z]) { offset.z = 0 }
            let move = CombatMove(offset: offset, height: p.z + offset.z > drop ? 1500 : 0, material: 1)
            p = jack.integrate(at: p, move: move, playerHeight: harry.point.y, delta: dt)
            jack.animate(delta: dt, assets: assets)

            let clock = jack.clock
            let group = jack.locked || now < taken ? 3 : 0
            let row = [
                jack.control.rawValue, clock.motion.rawValue * 2 + (clock.active ? 1 : 0), clock.time, clock.alpha,
                clock.key,
                jack.yaw, p.x, p.y, p.z, jack.speed, jack.fallSpeed, jack.drive, jack.phase, jack.entry, jack.heading,
                jack.target.x, jack.target.y, Int(jack.unseen), jack.wait, jack.planned ? 1 : 0,
                jack.cooldown ? 1 : 0, jack.settled ? 1 : 0, jack.locked ? 1 : 0, group, jack.twist,
                jack.detected ? 1 : 0, attacks, Int(random.seed),
            ]
            for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
        }

        return check
    }

    private func target(at now: Int) -> RomperTarget {
        let time = now % 16384, back = time > 8192
        let step = GroanerMovement.offset((speed * (back ? 16384 - time : time)) >> 12, along: heading)
        let point = player &+ [step.x, 0, step.y + (now >= leaves ? 200000 : 0)]
        return RomperTarget(
            point: point, heading: heading + (back ? 2048 : 0), speed: speed,
            floor: point.z > drop ? 1500 : 0)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperPursuit() throws {
    let assets = try RomperAssets(romperDisc())
    let expected: [Int: [UInt32]] = [
        25: [
            0x2f42a2a1, 0x0372480e, 0xcba36e5b, 0xa2efb9bd, 0xd66d6a48, 0x9c422969,
            0x761de0cc, 0x3eacaadb, 0x2c61acb9, 0x21ded632, 0x012aade8, 0xe6a0bff8,
            0x4dc28cf2, 0x6b0fd7e7, 0xadc0cabc, 0x5b33293e, 0xd541aa2c, 0x24a3f378,
        ],
        120: [
            0x2362817a, 0xf07fde18, 0x8465e94a, 0x8565b29c, 0xb6fea57f, 0x924c6375,
            0xc9eee811, 0xaa5122d6, 0x48ad8cf7, 0xe4b7ccbb, 0x231ae676, 0x99442806,
            0x84f69426, 0xc6856884, 0x06d04f7c, 0x95096fd7, 0x1a0174c7, 0xc7aaa0d1,
        ],
    ]
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == PursuitReplay.cases.count)
        for (i, q) in PursuitReplay.cases.enumerated() {
            #expect(q.run(hz: hz, assets: assets) == checks[i], "Pursuit \(i) at \(hz) Hz")
        }
    }
}

// func_8006FD90 and func_80070360 constants from Romper_Control_1...4.
// Distances round down to 64 Q12 units before the comparison.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperSenses() throws {
    let assets = try RomperAssets(romperDisc())
    func notices(
        _ control: RomperControl.State, _ distance: Int, yaw: Int = 0, noise: Int = 0, hidden: Bool = false,
        difficulty: CombatDifficulty = .normal
    ) -> Bool {
        var jack = RomperControl(yaw: yaw, assets: assets)
        jack.control = control
        if control == .crouch { jack.clock = RomperPlayback(.crouch, tracks: assets.tracks) }
        if control == .chase { jack.clock = RomperPlayback(.run, tracks: assets.tracks, key: 113) }
        if control == .creep { jack.clock = RomperPlayback(.creep, tracks: assets.tracks, key: 140) }
        let view = RomperView(
            player: RomperTarget(point: [0, 0, distance]), noise: noise, difficulty: difficulty,
            canLeap: true, step: CombatStep(delta: 164, control: 164))
        let probe = WallProbe(walls: [], from: .zero, player: [0, distance])
        var random = CombatRandom()
        jack.pursue(view, from: .zero, probe: probe, assets: assets, random: &random) { hidden }
        return (control == .crouch || control == .wander) ? jack.detected || jack.control != control : jack.unseen == 0
    }

    // 1.8 m behind and 5.8 m ahead until he starts to run.
    for control in [RomperControl.State.crouch, .wander] {
        #expect(notices(control, 23744) && !notices(control, 23808))
        #expect(notices(control, 7360, yaw: 2048) && !notices(control, 7424, yaw: 2048))
        // The squared cone leaves a quarter of the reach to either side.
        #expect(notices(control, 11456, yaw: 1024) && !notices(control, 11520, yaw: 1024))
        #expect(!notices(control, 23744, hidden: true))
    }
    // Then 2.5 m and 8.5 m with a linear cone.
    for control in [RomperControl.State.chase, .creep] {
        #expect(notices(control, 34816) && !notices(control, 34880))
        #expect(notices(control, 10240, yaw: 2048) && !notices(control, 10304, yaw: 2048))
        #expect(notices(control, 22528, yaw: 1024) && !notices(control, 22592, yaw: 1024))
    }

    // Harry's noise reaches through a wall. Each control has its own factor.
    // Easy only listens while creeping, the other levels only elsewhere.
    let ranges: [(RomperControl.State, Int)] = [(.crouch, 6400), (.wander, 2304), (.chase, 3072), (.creep, 3072)]
    for (control, limit) in ranges {
        let deaf: [CombatDifficulty] = control == .creep ? [.normal, .hard] : [.easy]
        for difficulty in CombatDifficulty.allCases {
            let hears = !deaf.contains(difficulty)
            #expect(notices(control, limit - 64, noise: 64, hidden: true, difficulty: difficulty) == hears)
            #expect(!notices(control, limit, noise: 64, hidden: true, difficulty: difficulty))
        }
    }
}

@Test func combatRomperHealth() {
    // Romper_Init with the first draw of seed 1514, computed apart.
    let roll = Int((UInt32(1514) &* 1664525 &+ 1013904223) >> 17)
    let expected = [1843200 - roll, 1843200 + roll, ((6144 + roll % 2048) * 1843200) / 4096]
    for (difficulty, health) in zip([CombatDifficulty.easy, .normal, .hard], expected) {
        var random = CombatRandom()
        #expect(RomperHealth(difficulty, random: &random).amount == health)
    }
}

// The assembled actor on a street, with real rays, hulls and collision.
// This is a regression test of the wiring, not a source comparison.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperStreet() throws {
    let assets = try RomperAssets(romperDisc())
    let street = try combatStreet()
    var random = CombatRandom()
    var slots = [-4096, 4096].map {
        Romper(at: [$0, 0, -20000], yaw: 0, difficulty: .normal, assets: assets, random: &random)
    }
    let start = slots.map(\.positionQ12)
    var injury = PlayerInjury(location: .town)
    var placement = PlayerPin.Placement(point: [0, 0], yaw: 2048)
    var clock = CombatClock()
    var catches: [Int] = [], drains = 0, polls = 0, escaped = false

    for _ in 0..<(120 * 12) {
        let step = clock.next(raw: 34)
        if step.control > 0 { polls += 1 }
        let captor = catches.last.map { slots[$0].state }
        _ = injury.receive(heading: (captor?.yaw ?? 0) - placement.yaw, changingGait: false)
        _ = injury.advance(delta: step.delta)
        if injury.pin != nil, let slot = catches.last, let captor {
            let p = slots[slot].positionQ12
            let side = PlayerPin.Captor(
                point: [p.x, p.z], yaw: captor.yaw, time: captor.clock.time,
                spot: captor.pinTarget ?? placement.point)
            _ = injury.struggle(step, captor: side, placement: &placement, pressed: polls % 3 == 0)
            if injury.pin == nil { escaped = true }
        }

        let point = SIMD3(placement.point.x, 0, placement.point.y)
        let world = CombatSpace.world(point)
        let harry = injury.pin.map { ActorCylinder.harry(world, pinned: $0.body) } ?? .harry(world)
        for i in slots.indices {
            let free = injury.protection == nil && !slots.contains(where: \.state.locked)
            let view = RomperView(
                player: RomperTarget(point: point, yaw: placement.yaw), noise: 0,
                difficulty: .normal, canLeap: free, step: step)
            let result = slots[i].advance(
                view, harry: harry, held: injury.held, collision: street,
                others: [slots[1 - i].cylinder], random: &random)
            if result.contact != nil {
                injury.grab(from: i)
                catches.append(i)
            }
            if let drain = result.drain {
                injury.contact(drain.damage, from: i, attack: 55)
                drains += 1
            }
            #expect(slots[i].positionQ12.y <= 0)
        }
        // Only one of them jumps or holds at a time.
        #expect(slots.filter(\.state.locked).count <= 1)
    }

    #expect(slots.indices.allSatisfy { slots[$0].state.detected && slots[$0].positionQ12 != start[$0] })
    #expect(!catches.isEmpty && drains > 0 && escaped && !injury.dead)
}
