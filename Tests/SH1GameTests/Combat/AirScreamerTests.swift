import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// SLES-01514, MAP2_S00. The 52 table entries below are offsets from
// 0x800cb370, independently checked against the PAL function boundaries.
// The outdoor controller omits the café-only logic in entries 46–51.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirBanks() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let resources = try CombatAssets(disc)
    let bird = resources.airScreamer
    #expect(bird.name == "BIRD" && bird.motionPath == "ANIM/BIRD.ANM")
    #expect(bird.texturePath == "CHARA/REBIRD.TIM" && bird.frameCount == 524 && bird.jointCount == 17)
    #expect(bird.motion.joints.map(\.parent) == [-1, 0, 16, 16, 3, 4, 16, 6, 7, 1, 9, 10, 1, 12, 1, 14, 0])
    let overlay = try disc.file("VIN/MAP2_S00.BIN")
    let entries = [
        0xa178, 0xa3d8, 0xa5cc, 0xa7ec, 0xa94c, 0xad00, 0xb070, 0xb444, 0xb820, 0xbc10, 0xbefc, 0xc31c,
        0xc530, 0xc754, 0xc9e4, 0xcda8, 0xceac, 0xd348, 0xd424, 0xd7d0, 0xdb4c, 0xdf14, 0xe2f4, 0xe6b4,
        0xea94, 0xeda0, 0xefc0, 0xf230, 0xf5dc, 0xf6ec, 0xfb48, 0xfc5c, 0xfd90, 0xfe94, 0x10284, 0x10608,
        0x10a7c, 0x10f40, 0x112a8, 0x11650, 0x119e0, 0x11bc8, 0x11ef4, 0x12254, 0x12360, 0x12794,
        0x12894, 0x1289c, 0x128a4, 0x128ac, 0x128b4, 0x128bc,
    ]
    #expect((0..<52).map { overlay.u32(0x253d8 + $0 * 4) - 0x800cb370 } == entries)
    let keys = AirScreamerMotion.allCases.flatMap { $0.track.keys }
    #expect(Set(keys) == Set(0..<524))
    try AirScreamerMotion.validate(overlay)
    for offset in [0x1a0, 0x12e8 + 4, 0x1390 + 32 + 14, 0x1390 + 32 * 17 + 8, 0x20e0, 0x253d8 + 12 * 4, 0x128bc] {
        var changed = overlay
        changed[offset] ^= 1
        #expect(throws: FormatError.self) { try AirScreamerMotion.validate(changed) }
    }
    #expect(throws: FormatError.self) { try AirScreamerMotion.validate(overlay.prefix(0x254a7)) }
}

@Test func combatAirClock() {
    // EUR air_screamer.c 42–97, 13113–13364 + anim.c 17–29, 213–400.
    // Original C run with an unlocked actor, flat floor, recording BonesUpdate.
    // Two traces per pair: incoming link from 440, then active at first key + 1027.
    let traces: [Int32] = [
        -490561521, -1042847632, -1240300131, -628650078, 1196827617, 1983967693,
        1145020351, -86150276, -768471850, -574899496, -1196591328, -2039144964,
        -1522282100, -156209234, 427718338, -351089412, -466807567, 407093997,
        -109955233, -1162030203, 147984721, -851446539, 1083180523, 662351093,
        2050199547, -1364756162, 364887190, -1364756162, -1581176660, 2011106241,
        387348438, 1671729250, -810792116, 2102794973, 535031247, -121866870,
        1067607076, -1283277034, 187950167, 209199142, 442680948, -769133720,
        -1398795584, 1300303083, 1428177705, -1364756162, 735079302, -806580183,
        2137599623, -101898256, 1828006420, -1199210374, -312765821, -589200985,
    ]
    for motion in AirScreamerMotion.allCases {
        for active in [false, true] {
            var clock = active ? AirPlayback(motion, fraction: 1027) : AirPlayback(.standing, key: 440)
            if !active { clock.link(motion) }
            let driver =
                active
                ? AirPlayback.Driver(
                    control: .alertGround, forward: -10101, turn: 2, fall: -2785, altitude: 41222, dead: true)
                : AirPlayback.Driver(control: .freeFlight, forward: 18063, turn: 515, fall: 2123, altitude: 4672)
            var trace: Int32 = 0
            for _ in 0..<(active ? 119 : 123) {
                clock.advance(delta: active ? 164 : 163, driver: driver)
                let pose = clock.sample
                let status = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                for value in [
                    status, clock.key, clock.time, clock.alpha, pose.frame, pose.next, Int(pose.fraction * 4096),
                ] {
                    trace = trace &* 31 &+ Int32(value)
                }
            }
            #expect(trace == traces[2 * (motion.rawValue - 1) + (active ? 1 : 0)], "\(motion), active \(active)")
        }
    }
    var bite = AirPlayback(.standing, key: 442)
    bite.link(.standBite)
    let driver = AirPlayback.Driver(control: .standBite)
    bite.advance(delta: 163, driver: driver)
    #expect(bite.time == 1810432 && bite.key == 442 && bite.alpha == 1630)
    bite.advance(delta: 163, driver: driver)
    #expect(bite.time == 0 && bite.key == 442 && bite.alpha == 3260 && !bite.active)
    bite.advance(delta: 163, driver: driver)
    #expect(bite.key == 0 && bite.active)
    for _ in 0..<14 { bite.advance(delta: 163, driver: driver) }
    #expect(bite.key == 11 && bite.motion == .standing && !bite.active)
    let glide = AirPlayback(.glide)
    #expect(glide.rate(.init(control: .freeFlight, forward: 18063, fall: 2123)) == 81253)
    let walk = AirPlayback(.walk)
    #expect(walk.rate(.init(control: .freeFlight, forward: -2047)) == 81920)
    #expect(walk.rate(.init(control: .freeFlight, forward: -2048)) == -81920)
    #expect(walk.rate(.init(control: .freeFlight, forward: 2250, turn: -500)) == -90000)
    let stun = AirPlayback(.stunned)
    #expect(stun.rate(.init(control: .freeFlight, dead: true)) == 0)
    #expect(stun.rate(.init(control: .freeFlight)) == 20480)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirPoses() throws {
    // SLES-01514 BIRD.ANM at +404, 147 bytes/key. Independent signed-byte
    // interpolation, parent traversal and Q8 transforms with libkmath's sine
    // table, sharedFunc_800D7560 and 800D7B14. Coordinates in native Q12.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let model = try Library(url: URL(fileURLWithPath: path)).model("BIRD")
    func sample(_ frame: Int, _ alpha: Int) -> PoseSample {
        .init(frame: frame, next: frame + 1, fraction: Float(alpha) / 4096)
    }
    let bite = AirPose(model: model, sample: sample(2, 1588), position: .zero, yaw: 0)
    #expect(bite[.head] == [128, -5344, 3104])
    let torso: [SIMD3<Int>] = [
        [0, -3504, -256], [-352, -2880, -352], [336, -2880, -352], [-384, -1760, 624], [416, -1472, -816],
        [16, -4944, 1392], [-336, -4896, 1088], [352, -4896, 1088], [0, -3504, -256],
    ]
    #expect(AirScreamerPoint.body.map { bite[$0] } == torso)
    let hover = AirPose(model: model, sample: sample(17, 2048), position: [5111, -3612, -121], yaw: 450, bend: 318)
    #expect(hover[.head] == [6288, -4704, 1728])
    #expect(hover[AirScreamerPoint.body[8]] == [4560, -6848, -784])
    let glide = AirPose(model: model, sample: sample(39, 325), position: [-879, -6441, 208], yaw: 3133, bend: -411)
    #expect(glide[.head] == [-3152, -10176, 272])
    #expect(glide[AirScreamerPoint.body[0]] == [-80, -9552, 112])
    #expect(glide[AirScreamerPoint.body[6]] == [-1360, -11040, 240])
    #expect(glide[AirScreamerPoint.body[7]] == [-1312, -10864, 912])
    for (frame, y) in [(315, -3232), (327, -3296), (333, -3232), (339, -3232)] {
        let pose = AirPose(model: model, sample: .init(frame: frame), position: .zero, yaw: 0)
        #expect(pose[AirScreamerPoint.body[0]] == [0, y, -832])
        #expect(pose[AirScreamerPoint.body[8]] == [0, y, -832])
    }
}

@Test func combatAirStrikeClock() {
    // EUR MAP2_S00 controls 12, 25 and 40, movement writers stubbed,
    // DamageTake returning None. AI samples before the bones at dt 163.
    // Rng_TestProbability drew 2047 and 2048 on either side of the branch.
    let rows = [
        [5, 20, 6, 11, 10, 10, 11, 10],
        [5, 26, 6, 24, 23, 23, 24, 23],
        [11, 32, 12, 39, 39, 39, 42, 42],
    ]
    for (i, kind) in AirAttack.allCases.enumerated() {
        let row = rows[i]
        for connected in [false, true] {
            for alternate in [false, true] {
                for seed: UInt32 in [1541, 681] {
                    var random = CombatRandom(seed: seed, recording: true)
                    var mode = alternate ? (kind == .scratch ? 5 : 3) : 1
                    var clock = AirPlayback(kind.approach)
                    var step = 0, first = -1, exit = -1, next = -1
                    for tick in 0...40 {
                        let outcome = kind.prepare(&clock, step: &step, hit: first >= 0 && connected)
                        if outcome != .stay {
                            exit = tick
                            next = kind.resume(outcome, mode: &mode, random: &random).rawValue
                            break
                        }
                        clock.advance(delta: 163, driver: .init(control: kind.control))
                        if first == -1, clock.motion == kind.motion, clock.active,
                            clock.key >= kind.motion.track.keys.lowerBound + kind.attack.window.lowerBound
                        {
                            first = tick
                        }
                    }
                    #expect(first == row[0] && exit == row[connected ? 2 : 1])
                    if !connected {
                        #expect(next == row[alternate ? 5 : (seed == 1541 ? 3 : 4)])
                    } else {
                        #expect(next == row[alternate ? (seed == 1541 ? 6 : 7) : 3])
                    }
                    let draws = kind != .scratch && connected == alternate ? 1 : 0
                    #expect(random.draws?.count == draws)
                    #expect(mode == (alternate ? (kind == .scratch ? (connected ? 1 : 5) : 2) : 1))
                }
            }
        }
        var wrong = AirPlayback(.takeOff)
        var step = 0
        #expect(kind.prepare(&wrong, step: &step, hit: false) == .stay)
        #expect(step == 1 && wrong.motion == .takeOff)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirContacts() throws {
    // PAL body points and func_80080478 from the same independent pose
    // calculation as combatAirPoses. Combat_AttackHitLineUpdate, MeleeHitCheck
    // and HitApply with clear sight, host atan2, flat floor, seed 1514.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let model = try Library(url: URL(fileURLWithPath: path)).model("BIRD")
    let street = try combatStreet()
    let poses: [(Int, Int, Int, Int, SIMD3<Int>)] = [
        (2, 1588, 0, 0, .zero), (17, 2048, 450, 318, [5111, -3612, -121]), (39, 325, 3133, -411, [-879, -6441, 208]),
    ]
    let vectors: [(SIMD3<Int>, SIMD3<Int>, Int, Int)] = [
        ([16, -5040, 3184], [-16, -4880, 4016], -25, 900),
        ([6336, -4432, 1648], [6816, -4016, 2176], 481, 679),
        ([-1408, -6592, 296], [-1840, -5728, 408], -859, 309),
    ]
    let hits: [(Int, Int, Int, Int, SIMD3<Int>, Int)] = [
        (2, 1588, 0, 4100, [-20, -4866, 4087], 90816),
        (20, 0, -672, 3376, [-67, -5170, 3619], 74304),
        (36, 0, -4096, 2176, [255, -4808, 2325], 41280),
    ]
    for (i, kind) in AirAttack.allCases.enumerated() {
        let (key, alpha, yaw, bend, base) = poses[i]
        let pose = AirPose(
            model: model, sample: .init(frame: key, next: key + 1, fraction: Float(alpha) / 4096),
            position: base, yaw: yaw, bend: bend)
        let line = kind.line(pose)
        let (start, end, heading, pitch) = vectors[i]
        #expect(line.start == start && line.end == end)
        #expect(line.aim.yaw == heading && line.aim.pitch == pitch)
        let (frame, frac, height, z, point, damage) = hits[i]
        let target = BodyVolume.harry([0, 0, -Float(z) / 4096])
        let eye = SIMD3<Float>(0, 1.5, 0)
        let clock = AirPlayback(kind.motion, key: frame, fraction: frac)
        let real = AirPose(model: model, sample: clock.sample, position: [0, height, 0], yaw: 0)
        var strike = AirStrike()
        let result = strike.update(kind, clock: clock, pose: real, eye: eye, target: target, collision: street)
        let hit = try #require(result)
        #expect(hit.sample == 1 && hit.mask == 1 && hit.impulse == .zero)
        #expect(hit.contacts.first?.point == SIMD3<Float>(point) * SIMD3<Float>(1, -1, -1) / 4096)
        var random = CombatRandom()
        #expect(random.damageQ12(kind.attack.damage) == damage)
        #expect(strike.finished && strike.hit)
        #expect(strike.update(kind, clock: clock, pose: real, eye: eye, target: target, collision: street) == nil)
        #expect(strike.finished && !strike.hit)

        if kind == .hoverBite {
            // Key 22 still overlaps Harry geometrically, one key past the window.
            let lateClock = AirPlayback(.hoverBite, key: 22)
            let latePose = AirPose(model: model, sample: lateClock.sample, position: [0, -672, 0], yaw: 0)
            var late = AirStrike()
            #expect(
                late.update(
                    kind, clock: lateClock, pose: latePose, eye: eye,
                    target: target, collision: street) == nil)
        }
        // Keep contact geometry constant and vary only the gate.
        let window = kind.attack.window, first = kind.motion.track.keys.lowerBound
        for offset in [
            window.lowerBound - 1, window.lowerBound, window.upperBound - 1, window.upperBound, window.upperBound + 1,
        ] {
            var gate = AirStrike()
            let clock = AirPlayback(kind.motion, key: first + offset)
            let impact = gate.update(kind, clock: clock, pose: real, eye: eye, target: target, collision: street)
            #expect((impact != nil) == window.contains(offset))
        }
        var miss = AirStrike()
        for offset in window {
            let clock = AirPlayback(kind.motion, key: first + offset)
            #expect(
                miss.update(
                    kind, clock: clock, pose: real, eye: eye,
                    target: .harry([4, 0, 0]), collision: street) == nil)
            #expect(miss.finished == (offset == window.upperBound))
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirHull() throws {
    // PAL MAP2_S00 +0x1848, 524 words. EUR sharedFunc_800D2390,
    // 800D4A80, 800D82B8 and 800D8714. C run on the joint positions
    // calculated independently in combatAirPoses, with Q12 root lookup.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let frames = try AirFrames(disc.file("VIN/MAP2_S00.BIN"))
    let model = try disc.model("BIRD")
    var flags: UInt32 = 0
    var shapes = [Int]()
    for index in 0..<524 {
        flags = flags &* 31 &+ UInt32(frames[index].flags)
        shapes.append(frames[index].shape.rawValue)
    }
    #expect(flags == 0x62b04550)
    let runs = [
        (1, 12), (2, 14), (3, 30), (1, 20), (4, 24), (1, 15), (2, 15), (3, 24), (2, 34), (4, 2),
        (3, 26), (4, 27), (1, 60), (3, 9), (2, 3), (3, 18), (1, 7), (3, 13), (2, 9), (3, 3), (2, 18),
        (4, 1), (2, 24), (1, 8), (2, 17), (1, 29), (3, 21), (1, 41),
    ]
    #expect(shapes == runs.flatMap { Array(repeating: $0.0, count: $0.1) })
    let poses: [(Int, Int, Int, Int, SIMD3<Int>)] = [
        (2, 1588, 0, 0, .zero), (17, 2048, 450, 318, [5111, -3612, -121]),
        (39, 325, 3133, -411, [-879, -6441, 208]), (96, 0, 0, 0, .zero),
    ]
    let expected = [
        [-1038, -5378, -3208, 695, 0, 2457, 1966, 0, 328, 0, -328],
        [-1244, -4684, -2964, 1214, -327, 2662, 2293, 417, 505, -418, -506],
        [-1305, -4965, -3135, 531, -1228, 2867, 2621, -979, 91, 978, -92],
        [-82, -862, -472, 1459, 0, 1433, 1433, 0, 0, 0, 0],
    ]
    for (index, row) in poses.enumerated() {
        let (key, alpha, yaw, bend, base) = row
        let sample = PoseSample(frame: key, next: key + 1, fraction: Float(alpha) / 4096)
        let pose = AirPose(model: model, sample: sample, position: base, yaw: yaw, bend: bend)
        let hull = AirHull(pose: pose, position: base, shape: frames[key].shape, frames: frames)
        var values = [hull.height, hull.top, hull.middle, hull.radius, hull.bottom, hull.outer]
        for speed in [0, 1, -1] {
            let outer = hull.moving(at: base, shape: hull.shape, speed: speed, yaw: yaw, frames: frames)
            if speed == 0 {
                values.append(Int(outer.radius * 4096))
            } else {
                #expect(outer.radius == 1638.0 / 4096)
                values += [Int(outer.point.x * 4096) - base.x, Int(-outer.point.y * 4096) - base.z]
            }
        }
        #expect(values == expected[index])
    }

    // Incoming flags demote the grounded slot. The airborne midpoint is
    // 11,312 units above the street, 5,578 above the selected gun origin.
    let street = try combatStreet()
    func body(_ key: Int, _ base: SIMD3<Int>) -> BodyVolume {
        let pose = AirPose(model: model, sample: .init(frame: key), position: base, yaw: 0)
        return AirHull(pose: pose, position: base, shape: frames[key].shape, frames: frames).volume(at: base)
    }
    let down = body(96, [0, 0, 8192])
    let high = body(365, [0, -8192, 16384])
    let trace = CombatTrace(bodies: [down, high], collision: street, flagged: [0])
    let origin = SIMD3<Float>(0, 5734.0 / 4096, 0)
    #expect(trace.lock(from: origin, yaw: 0, previous: nil, search: AimRules().raise) == AimLock(index: 1, pitch: 1238))
    #expect(trace.first(from: origin, along: [0, 0, -5]) == nil)
    #expect(trace.first(from: origin, along: high.center - origin)?.index == 1)
    #expect(trace.first(from: origin, along: down.center - origin)?.index == 0)
}

@Test func combatAirFloor() {
    // EUR sharedFunc_800D6A60. Wall result and floor injected at dt 163.
    // A floor crossing reports the reflected component only on first contact.
    let cases = [
        [-96, 95, 2392, 0, -1, 2392, 0], [-96, 96, 2412, 0, 0, 0, -2412], [-96, 97, 2440, 0, 0, 0, -2440],
        [-12, 112, 3000, -16, -16, 0, 0], [0, -1, -128, 0, -1, -128, 0], [-700, 83, 2088, 0, -617, 2088, 0],
    ]
    for (i, row) in cases.enumerated() {
        let offset = SIMD3(41, row[1], -56)
        let result = AirStep(
            from: [0, row[0], 0], offset: offset, velocity: [1090, row[2], -1492],
            contact: .init(offset: offset, height: row[3], material: 1, blocked: i == 5),
            shape: .hovering, delta: 163, floorAt: { _ in row[3] })
        #expect(result.position == [41, row[4], -56])
        #expect(result.landed == (i == 1 || i == 2))
        #expect(result.velocity == [i == 5 ? 1030 : 1090, row[5], i == 5 ? -1408 : -1492])
        #expect(result.response == [i == 5 ? -60 : 0, row[6], i == 5 ? 84 : 0])
    }
    for floor in [-2047, -2048, -2049] {
        let result = AirStep(
            from: .zero, offset: [128, 1, 0], velocity: [3216, 26, 0],
            contact: .init(offset: [128, 1, 0], height: floor, material: 1),
            shape: .gliding, delta: 163, floorAt: { $0.x == 0 ? 0 : floor })
        #expect(result.blocked == (floor < -2048))
        #expect(result.position.x == (floor < -2048 ? 0 : 128))
    }
}

@Test func combatAirDamage() {
    // EUR AirScreamer_Init 780–818 and AirScreamer_DamageTake 902–1006.
    // Original C, outdoor branch, Rng_RandQ12 seed 1514, dt 163.
    let hp = [1466880, 1748280, 2029680]
    for (i, difficulty) in CombatDifficulty.allCases.enumerated() {
        var random = CombatRandom(recording: true)
        let life = AirHealth(difficulty: difficulty, random: &random)
        #expect(life.value == hp[i])
        #expect(random.seed == (difficulty == .normal ? 3533995073 : 2594449580))
        #expect(random.draws?.count == (difficulty == .normal ? 1 : 2))
    }
    // HP, variant, attack, pending damage, multiplier, yaw difference,
    // active row, resulting Q12 HP and response.
    let rows = [
        [390, 0, 1, 1, 4096, 1365, 47, 1597439, 0], [390, 0, 1, 1, 4096, 1366, 47, 1597439, 2],
        [390, 0, 1, 81920, 4096, 0, 47, 1515520, 0], [390, 0, 1, 81921, 4096, 0, 47, 1515519, 1],
        [390, 0, 0, 1, 4096, 0, 47, 1597439, 1], [390, 0, 32, 409600, 4915, 0, 47, 1105940, 1],
        [390, 0, 33, 1433600, 2457, 0, 47, 737490, 1], [125, 0, 32, 20480, 4096, 0, 47, 491520, 3],
        [125, 0, 32, 20481, 4096, 0, 47, 491519, 4], [126, 0, 32, 20481, 4096, 0, 47, 495615, 0],
        [2, 0, 32, 123, 4915, 0, 43, 6415, 3], [390, 3, 1, 122880, 4096, 0, 47, 1413120, 0],
        [390, 3, 4, 122881, 4096, 0, 47, 1413119, 1], [390, 3, 11, 122881, 4096, 0, 47, 1474559, 0],
        [390, 3, 34, 720891, 4096, 0, 47, 1236995, 1],
    ]
    for row in rows {
        var life = AirHealth(row[0] * 4096)
        life.contact(row[3], attack: row[2])
        let response = life.take(row[4], heading: row[5], injured: row[6] == 43, delta: 163, large: row[1] == 3)
        #expect(life.value == row[7] && response.rawValue == row[8] && life.pending == 0)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirSteering() throws {
    // EUR MAP2_S00 sharedFunc_800DF358, 800D5C90 and 800E0514 feeding
    // 800D6EC4. Actor at origin, constant target (-1040,436,2222),
    // dt 163, host atan2. No translation or floor correction in this trace.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let frames = try AirFrames(Library(url: URL(fileURLWithPath: path)).file("VIN/MAP2_S00.BIN"))
    let checkpoints = [
        [1, 0, 3759, -9296, 228, 0, 0, -10, 202, 0, 0, -245],
        [1, 8, 0, 3480, 104, 0, 0, -247, -455, 0, 0, -292],
        [1, 20, 0, 22644, 3972, 0, 0, -91, -455, 0, 0, 247],
        [1, 35, 0, 46599, 3826, 0, 0, -5, 127, 0, 0, -156],
        [2, 0, 3596, -10241, 224, 0, 0, -10, 121, 0, 0, -245],
        [2, 8, 0, -5025, 47, 0, 0, -233, -625, 0, 0, -202],
        [2, 20, 0, 0, 3843, 0, 0, -29, -625, 0, 0, 332],
        [2, 35, 0, 0, 3808, 0, 0, -10, -493, 0, 0, 0],
        [3, 0, 5226, -9997, 228, 8, 8, -10, 202, 217, 217, -245],
        [3, 8, 11746, -2829, 104, 124, -75, -247, -466, -222, 0, -292],
        [3, 20, 16384, 0, 3972, -3, -75, -91, -466, 0, 0, 247],
        [3, 35, 16384, 0, 3826, -3, 57, -5, 127, 0, 285, -156],
    ]
    for (i, kind) in AirAttack.allCases.enumerated() {
        var movement = AirMovement(yaw: 220)
        movement.yawSpeed = 420
        movement.forward = 4411
        movement.fall = -10893
        for tick in 0..<36 {
            let angle = AimOffset.wrap(CombatAngles.angle(-1040, 2222) - movement.yaw)
            let drive = AirDrive.strike(kind, angle: angle, rise: 436, frames: frames)
            movement.steer(drive, gliding: kind == .scratch, delta: 163)
            guard let expected = checkpoints.first(where: { $0[0] == i + 1 && $0[1] == tick }) else { continue }
            let actual = [
                i + 1, tick, movement.forward, movement.fall, movement.yaw, movement.pitch, movement.roll,
                movement.bend, movement.yawSpeed, movement.pitchSpeed, movement.rollSpeed, movement.bendSpeed,
            ]
            #expect(actual == expected)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirPursuit() throws {
    // AirScreamer_Control_10/23/38. The open fixture puts Harry at
    // the origin facing the attacker. Positive Y is down in native space.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let collision = try combatStreet()
    var field = AirField(player: .zero, yaw: 2048, collision: collision, ceilings: AirCeilings([], around: .zero))
    var random = CombatRandom()
    func make(_ k: AirAttack, z: Int, y: Int? = nil) -> AirScreamer {
        let p: SIMD3<Int> = [0, y ?? (k == .standBite ? 0 : -6553), z]
        return AirScreamer(k, at: p, yaw: 0, field: field, assets: assets, random: &random)
    }
    func entry(_ k: AirAttack, z: Int, y: Int? = nil) -> Int {
        var bird = make(k, z: z, y: y)
        _ = bird.advance(field, delta: 163, random: &random)
        return bird.control.rawValue
    }
    #expect(entry(.standBite, z: -3500) == 12)
    #expect(entry(.standBite, z: -3900) == 10)
    #expect(entry(.hoverBite, z: -3300) == 25)
    #expect(entry(.hoverBite, z: -3300, y: -5600) == 23)
    #expect(entry(.hoverBite, z: -3300, y: -10000) == 23)
    // 4 m/s, d = [1.4,2.2] m, allowed time strictly inside [0.35,0.55] seconds.
    #expect(entry(.scratch, z: -5650) == 38)
    #expect(entry(.scratch, z: -7300) == 40)
    // Q12_SQUARE then SquareRoot12. Adjacent Z values index entries
    // 77/78 (8984/9042), bracketing the upper limit at 2246/2260.
    #expect(entry(.scratch, z: -9043) == 40)
    #expect(entry(.scratch, z: -9044) == 38)
    field.canAttack = false
    #expect(entry(.standBite, z: -3500) == 11)
    #expect(entry(.hoverBite, z: -3300) == 24)
    #expect(entry(.scratch, z: -7300) == 38)
    field.canAttack = true
    for kind in AirAttack.allCases {
        var bird = make(kind, z: kind == .scratch ? -12288 : -8192)
        var connected = false
        for t in 0..<240 {
            let contact = bird.advance(field, delta: ((t + 1) * 4096) / 120 - (t * 4096) / 120, random: &random)
            if let contact {
                #expect(contact.kind == kind)
                #expect(contact.hit.mask == 1)
                #expect(bird.control == kind.control)
                #expect(bird.strike.hit)
                #expect(bird.advance(field, delta: 34, random: &random) == nil)
                #expect(bird.control.rawValue == kind.control.rawValue - 1)
                connected = true
                break
            }
        }
        #expect(connected)
    }

    // A solid wall masks sight without erasing the last known point.
    let wall = StreetBarrier(start: [-3, 1], end: [3, 1], radius: 0, height: 3)
    let hidden = AirField(player: .zero, collision: try combatStreet(walls: [wall]), ceilings: field.ceilings)
    for kind in AirAttack.allCases {
        var bird = make(kind, z: -12288)
        _ = bird.advance(hidden, delta: 163, random: &random)
        #expect(!bird.sense.visible)
        #expect(bird.control.rawValue == kind.control.rawValue + 1)
        _ = bird.advance(field, delta: 163, random: &random)
        #expect(bird.sense.visible)
        #expect(bird.control.rawValue == kind.control.rawValue - 2)
    }
    #expect(assets.ceilings.count == 176)
    for zone in assets.ceilings {
        let point: SIMD3<Int> = [
            (zone.x.lowerBound + zone.x.upperBound) / 2, 0, (zone.z.lowerBound + zone.z.upperBound) / 2,
        ]
        let hit = AirCeilings([zone], around: point).query(point)
        #expect(hit.distance == 0 && hit.height == zone.height)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirRecovery() throws {
    // Controls 16/29/44, 17/32/45 and 2. Stun and death enter
    // the same fall. Only the living body accepts a grounded finisher.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let field = AirField(
        player: .zero, yaw: 2048, collision: try combatStreet(), ceilings: AirCeilings([], around: .zero))
    for (k, recoil, fall) in [(AirAttack.standBite, 16, 17), (.hoverBite, 29, 32), (.scratch, 44, 45)] {
        var random = CombatRandom()
        let p: SIMD3<Int> = [0, k == .standBite ? 0 : -6553, k == .scratch ? -12288 : -8192]
        var bird = AirScreamer(k, at: p, yaw: 0, field: field, assets: assets, random: &random)
        let hp = bird.healthQ12
        bird.hit(50 * 4096, attack: 30, impulse: .zero)
        #expect(bird.healthQ12 == hp)
        _ = bird.advance(field, delta: 34, random: &random)
        #expect(bird.control.rawValue == recoil && bird.healthQ12 == hp - 50 * 4096)
        var dead = bird
        // At the 0.6 multiplier, two numbers isolate the <=120 HP and <=0 cases.
        bird.hit((bird.hp - 80) * 6827, attack: 30, impulse: .zero)
        dead.hit(1000 * 4096, attack: 30, impulse: .zero)
        _ = bird.advance(field, delta: 34, random: &random)
        _ = dead.advance(field, delta: 34, random: &random)
        #expect(bird.control.rawValue == fall && bird.hp == 80)
        #expect(dead.control.rawValue == fall && dead.hp == 0)
        for t in 0..<540 {
            let delta = ((t + 1) * 4096) / 120 - (t * 4096) / 120
            _ = bird.advance(field, delta: delta, random: &random)
            _ = dead.advance(field, delta: delta, random: &random)
        }
        #expect(bird.control.rawValue == 2 && bird.lowAimPriority && bird.clock.motion == .stunned)
        #expect(bird.positionQ12.y == 0)
        #expect(dead.healthQ12 == -1 && !dead.lowAimPriority)
        bird.hit(1000 * 4096, attack: 3, impulse: .zero)
        _ = bird.advance(field, delta: 34, random: &random)
        #expect(bird.clock.motion == .death && bird.healthQ12 == 0)
        for _ in 0..<75 { _ = bird.advance(field, delta: 163, random: &random) }
        #expect(bird.healthQ12 == -1)
    }
}
