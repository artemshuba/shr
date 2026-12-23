import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func scratcherDisc() throws -> Library {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    return try Library(url: URL(fileURLWithPath: path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherAssets() throws {
    let disc = try scratcherDisc()
    let bank = try ScratcherAssets(disc)
    #expect(bank.model.name == "SLT")
    #expect(bank.model.triangles == 202)
    #expect(bank.model.frameCount == 293)
    #expect(bank.model.jointCount == 20)
    #expect(bank.model.atlas.width == 128 && bank.model.atlas.height == 128)
    #expect(bank.model.atlas.palettes == 5)
    // SLES-01514 MAP5_S00 +0xFBC0. Skip sentinel pair 0. Read
    // start, end, link speed, active speed and successor independently.
    var checksum: UInt32 = 0
    for motion in ScratcherMotion.allCases {
        let t = bank.tracks[motion]
        for x in [motion.rawValue, t.keys.lowerBound, t.keys.upperBound, t.link, t.rate, t.next?.rawValue ?? -1] {
            checksum = checksum &* 31 &+ UInt32(truncatingIfNeeded: x)
        }
    }
    #expect(checksum == 0x7a68d5e2)
    #expect(bank.tracks[.overheadStrike].keys == 98...115)
    #expect(bank.tracks[.groundStrike].keys == 116...135)
    #expect(bank.tracks[.overheadStrike].next == .overheadIdle)
    #expect(bank.tracks[.groundStrike].next == .groundIdle)
    let map = try disc.file("VIN/MAP5_S00.BIN")
    // Dispatch, the two argument sites and the common entry point.
    for offset in [0x13b4, 0x7828, 0x784c, 0x9008, 0x9048, 0x9690, 0x9778, 0x99e8, 0x9af8] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try ScratcherAssets.validate(mutated) }
    }
    #expect(throws: FormatError.self) { try ScratcherAssets.validate(map.prefix(0xff20 + 99 * 20 - 1)) }
    var mutated = map
    mutated[0xfbc0 + 5 * 32 + 22] = 9
    #expect(throws: FormatError.self) { try EnemyTracks<ScratcherMotion>(mutated, at: 0xfbc0, frames: 293) }
    #expect(throws: FormatError.self) { try EnemyTracks<ScratcherMotion>(map.prefix(0xff1f), at: 0xfbc0, frames: 293) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherClock() throws {
    // EUR ae9ba34 hanged_scratcher.c 1169–1302, hanged_scratcher.h
    // 73–126 and anim.c 213–400. Each entry folds 96 ticks at 25 Hz
    // then 96 at 120 Hz, starting afresh in the same raw status.
    // Entrance trigger goes high on tick 3. Fall rate resumes at 20.
    let tracks = try ScratcherAssets(scratcherDisc()).tracks
    let normal: [UInt32] = [
        0x349ee9a4, 0x251b9600, 0x0c7be7e4, 0x6b0c0075, 0x70263009, 0x214f7405,
        0xbd19ffb4, 0x94629f43, 0xb94607c7, 0x19822e62, 0x2edf7a83, 0x3f127ef4,
        0x695150c2, 0x3c3e19fb, 0xd87d65d1, 0x2e93cc92, 0x1f0bbf5a, 0xa8d64c29,
        0xa34c64aa, 0x29372d68, 0x58ebed9f, 0x62b3fe80, 0x1e0c6f03, 0x0f40fbef,
        0x1d5b45de, 0x6ce297fb, 0x78b97222, 0x17685a7a, 0xfcad3f3c, 0xdd5546f3,
        0x72533d90, 0x2da5234e, 0x3ef45e32, 0xbfae705f, 0x1a0feadf, 0xf00e48b9,
        0x5b87a182, 0x7051bc00, 0x1e98de02, 0x65466c00, 0xb855e9b4, 0x3ee6aa0d,
        0xb6fb2275, 0xeb7494ca, 0x0103bec4, 0xd4b11b65, 0x28845800, 0xe23ad800,
        0x5f513000, 0x2c35b000, 0x63b1bc00, 0xda00bc00,
    ]
    for difficulty in CombatDifficulty.allCases {
        var expected = normal
        if difficulty == .easy { expected[8...9] = [0x12eb2867, 0x55567009] }
        if difficulty == .hard { expected[6...9] = [0xc30e2836, 0x0b6fbd18, 0xf938bf37, 0x45c04043] }
        for status in 2...53 {
            let m = status / 2
            let motion = try #require(ScratcherMotion(rawValue: m))
            var check: UInt32 = 0
            let control = m <= 3 ? 14 : (m == 14 ? 1 : (m == 15 ? 5 : 7))
            for frequency in [25, 120] {
                var clock = ScratcherPlayback(status.isMultiple(of: 2) ? .groundIdle : motion, tracks: tracks)
                if status.isMultiple(of: 2) { clock.link(motion) }
                for tick in 0..<96 {
                    let delta = ((tick + 1) * 4096) / frequency - (tick * 4096) / frequency
                    let driver = ScratcherDriver(
                        control: try #require(ScratcherState(rawValue: control)), difficulty: difficulty,
                        speed: (600 * tick) % 15117,
                        turned: tick > 0 && tick.isMultiple(of: 4),
                        fallRate: tick < 20 ? 0 : 49152, triggered: tick >= 3)
                    clock.advance(delta: delta, driver: driver, tracks: tracks)
                    let row = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                    let sample = clock.sample
                    for v in [
                        row, clock.key, clock.time, clock.alpha, sample.frame, sample.next, Int(sample.fraction * 4096),
                    ] {
                        check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
                    }
                }
            }
            #expect(check == expected[status - 2], "SLT raw status \(status), \(difficulty)")
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherStrike() throws {
    // HangedScratcher_Control_4/15 with Combat_AttackPerform recording
    // arguments, fixed roots and the original playback. Three starting
    // headings, near and retreating targets, normal PAL and 120 Hz.
    let tracks = try ScratcherAssets(scratcherDisc()).tracks
    let expected: [UInt32] = [
        0x2309a03e, 0x6394316e, 0x2309a03e, 0x6394316e, 0xeebea703, 0x6ba440b1,
        0xa7f62190, 0x087b1a10, 0xdb084f1c, 0xfdba11bf, 0xc22b9d36, 0x1c93e96a,
    ]
    var index = 0
    for control in [4, 15] {
        for difficulty in CombatDifficulty.allCases {
            for hz in [25, 120] {
                var check: UInt32 = 0
                let overhead = control == 4
                for (yaw, distance) in [(0, 1536), (512, 30000), (-512, 5400)] {
                    var random = CombatRandom()
                    var clock = ScratcherPlayback(overhead ? .overheadIdle : .groundIdle, tracks: tracks)
                    clock.link(overhead ? .overheadStrike : .groundStrike)
                    var state = ScratcherControl(
                        control: try #require(ScratcherState(rawValue: control)), clock: clock, yaw: yaw, locked: true)
                    let start = SIMD3<Int>(0, overhead ? -14745 : -512, 0)
                    var first: Int?, last: Int?, release: Int?
                    for tick in 0..<(hz * 10) {
                        if state.control.rawValue != control { break }
                        let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
                        let request = state.strike(from: start, at: [0, 0, distance], delta: delta, random: &random)
                        if request != nil {
                            first = first ?? tick
                            last = tick
                        }
                        if !state.locked && release == nil { release = tick }
                        let status = state.clock.motion.rawValue * 2 + (state.clock.active ? 1 : 0)
                        let row: [Int] = [
                            state.control.rawValue, status, state.clock.time, state.yaw, state.speed, state.timer,
                            request?.kind.rawValue ?? 0, request?.aim.yaw ?? 0, request?.aim.pitch ?? 0,
                            request?.origin.y ?? 0, state.locked ? 1 : 0, Int(random.seed),
                        ]
                        for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
                        let driver = ScratcherDriver(control: state.control, difficulty: difficulty, speed: state.speed)
                        state.clock.advance(delta: delta, driver: driver, tracks: tracks)
                    }
                    if difficulty == .normal && hz == 25 && yaw == 0 {
                        #expect(first == (overhead ? 10 : 12))
                        #expect(last == (overhead ? 12 : 19))
                        #expect(release == (overhead ? 120 : 37))
                    }
                    #expect(!state.locked && state.control.rawValue == (overhead ? (distance > 24576 ? 3 : 2) : 7))
                }
                #expect(check == expected[index], "Control \(control), \(difficulty), \(hz) Hz")
                index += 1
            }
        }
    }
}

@Test func combatScratcherContacts() throws {
    // Original Combat_AttackHitLineUpdate, Combat_MeleeHitCheck and
    // Combat_HitApply against the default player box. Scan every Q12
    // distance on the forward axis, including the ground strike's blind spot.
    let street = try combatStreet()
    for kind in [ScratcherStrike.Kind.overhead, .ground] {
        let overhead = kind == .overhead
        var hits = 0, errors = 0
        for z in 0..<8192 {
            let pitch = overhead ? CombatAngles.angle((z >> 6) << 6, 1434) : 1024
            let strike = ScratcherStrike(
                kind: kind, origin: [0, overhead ? -5939 : -3276, 0],
                aim: CombatAngles(yaw: 0, pitch: pitch), offset: overhead ? 6 : 8)
            let target = BodyVolume.harry(CombatSpace.world([0, 0, z]))
            var sweep = MeleeSweep()
            let result = strike.contact(&sweep, eye: [0, 1.5, 0], player: target, collision: street)
            let expected = (overhead ? 0...2332 : 696...6266).contains(z)
            if (result != nil) != expected { errors += 1 }
            if result != nil { hits += 1 }
            if z == 1536 {
                let contact = try #require(result?.contacts.first)
                let point = CombatSpace.native(contact.point)
                #expect(point == (overhead ? [0, -5030, 971] : [0, -3276, 2479]))
                #expect(result?.impulse == .zero)
                var random = CombatRandom()
                let amount = random.damageQ12(kind.attack.damage)
                #expect(amount == 66048)
                let repeatHit = strike.contact(&sweep, eye: [0, 1.5, 0], player: target, collision: street)
                #expect(sweep.finished && repeatHit == nil)
            }
        }
        #expect(errors == 0 && hits == (overhead ? 2333 : 5571))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherHull() throws {
    // 14670 calls to HangedScratcher_CollisionUpdate with PAL rows, the
    // original lerp, signed yaw transform and nine incoming field_EE tags.
    let assets = try ScratcherAssets(scratcherDisc())
    let expected: [UInt32] = [
        0xe14fd356, 0xb2213680, 0x70bfcc56, 0xccc6dee8, 0xf225a55d, 0x3992d986,
        0x4820f446, 0xf41c279e, 0xcf35c81f, 0xffaf00d5, 0xe6bd127e, 0xb15547c5,
        0xf9960baa, 0x5aeb2d97, 0x820eb9b0, 0xb0de10f3, 0x4198b36b, 0x7d115724,
        0x3e42e4c0, 0x3160b240, 0x9912d7bb, 0xadc73e1d, 0x8ea6e13d, 0x9aee6940,
        0x9aee6940, 0x9aee6940,
    ]
    var count = 0
    for motion in ScratcherMotion.allCases {
        let keys = assets.tracks[motion].keys
        var check: UInt32 = 0
        for active in [false, true] {
            for key in keys.lowerBound..<(active ? keys.upperBound : keys.lowerBound + 1) {
                for tag in [0, 9, 17, 19, 21, 23, 31, 33, 37] {
                    for alpha in stride(from: 0, to: 4096, by: 1001) {
                        let hull = ScratcherHull(
                            motion: motion, active: active, frame: key, fraction: alpha,
                            previous: tag, assets: assets)
                        let cylinder = hull.cylinder(at: .zero, yaw: (key * 17 + alpha) & 4095)
                        let box = try #require(cylinder.inner)
                        let c = CombatSpace.native(box.center)
                        let o = CombatSpace.native([cylinder.point.x, 0, cylinder.point.y])
                        let q = GroanerMovement.q
                        let row = [
                            hull.previous, -q(box.top), -q(cylinder.bottom), -q(box.bottom), c.y,
                            q(cylinder.radius), q(box.radius), c.x, c.z, o.x, o.z,
                        ]
                        for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                        count += 1
                    }
                }
            }
        }
        #expect(check == expected[motion.rawValue - 1], "SLT collision, motion \(motion)")
    }
    #expect(count == 14670)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherDamage() throws {
    // EUR sharedFunc_800CFF74, controls 8–13 and the movement / animation
    // calls with an unobstructed plane. Impulse (-5000,1536,2500), initial
    // yaw 430, 8750 speed. Restore status 23's initial rate before
    // each replay. The player releases the target at three seconds.
    let assets = try ScratcherAssets(scratcherDisc())
    let expected: [UInt32] = [
        0x8d8ed0a9, 0xa4437137, 0x3c439657, 0x66ea4231, 0, 0x1eb4661b,
        0x31b11e69, 0x6a864b93, 0x62b50396,
    ]
    for ground in [false, true] {
        for trial in 0..<(ground ? 3 : 6) {
            var check: UInt32 = 0
            for hz in [25, 120] {
                var spawn = CombatRandom()
                var s = HangedScratcher(
                    overhead: !ground, at: [2048, 0, 2048], yaw: 430,
                    difficulty: .normal, assets: assets, random: &spawn)
                s.state.control = ground ? .groundStrike : .overheadStrike
                s.state.clock = ScratcherPlayback(
                    ground ? .groundStrike : .overheadStrike,
                    tracks: assets.tracks, key: ground ? 125 : 105)
                s.state.speed = 8750
                s.state.locked = true
                s.airborne = !ground
                let player = SIMD3<Int>(trial == 0 ? 2048 : 0, 0, 0)
                let material = trial >= 4 ? 7 : (trial == 3 ? 11 : 1)
                var random = CombatRandom(seed: trial == 5 ? 3 : 1514)
                for tick in 0..<(hz * 6) {
                    let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
                    let gravity = (delta * 98) / 10
                    if tick == 0 || (trial == 1 && tick == hz * 4) || (!ground && trial == 2 && tick == hz * 2) {
                        let amount = tick == 0 ? [30, 250, 400, 34, 400, 400][trial] : 200
                        s.hit(amount * 4096, impulse: CombatSpace.world([-5000, 1536, 2500]))
                    }
                    s.takeDamage(player: player, material: material, random: &random)
                    guard (8...13).contains(s.control.rawValue) else { break }
                    s.recover(
                        delta: delta, gravity: gravity, material: material, targeted: tick < hz * 3, random: &random)
                    let offset = s.travel(delta: delta, gravity: gravity)
                    let contact = s.integrate(CombatMove(offset: offset, height: 0, material: material))
                    s.animate(delta: delta)
                    let flags = (s.airborne ? 1 : 0) | (s.drop ? 2 : 0) | (s.recorded ? 4 : 0)
                    let landing = contact.map { $0.id * 256 + $0.volume } ?? 0
                    let status = s.clock.motion.rawValue * 2 + (s.clock.active ? 1 : 0)
                    let p = s.positionQ12
                    let row: [Int] = [
                        s.control.rawValue, status, s.clock.key, s.clock.time, s.clock.alpha, s.roll,
                        p.x, p.y, p.z, s.state.speed, s.fallSpeed, s.healthQ12, flags, s.down ? 1 : 0,
                        s.state.timer, s.state.locked ? 1 : 0, Int(random.seed), landing, s.recorded ? 1 : 0,
                    ]
                    for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                }
                if trial == 1 || trial == 2 {
                    #expect(s.recorded && s.healthQ12 == -1 && s.control.rawValue == 13)
                } else if trial == 3 {
                    #expect(s.control.rawValue == 6 && !s.airborne && s.roll == 0)
                } else if trial >= 4 {
                    #expect(s.healthQ12 == 1 && !s.drop && !s.state.locked)
                }
            }
            #expect(check == expected[(ground ? 6 : 0) + trial], "Ground \(ground) trial \(trial)")
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherRoutes() throws {
    // Controls 2,3,6,7, the original speed and heading macros, movement,
    // MAP5_S00 ceiling exits and playback. Stub the incoming sight result,
    // with an unobstructed floor for the twelve individual steering rays.
    let assets = try ScratcherAssets(scratcherDisc())
    let street = try combatStreet()
    let expected: [UInt32] = [
        0xf783292f, 0x3da2e0c2, 0x1ccd4925, 0x8cf45ae9, 0x17f687e5, 0xab1938ef,
        0x807d8a89, 0x465ae06a, 0xea9f779b, 0x6896f731, 0x0d84dbf3, 0x7a22b966,
    ]
    var index = 0
    for ground in [false, true] {
        for difficulty in CombatDifficulty.allCases {
            for hz in [25, 120] {
                var check: UInt32 = 0
                for trial in 0..<4 {
                    var random = CombatRandom()
                    var actor = HangedScratcher(
                        overhead: !ground, at: [0, 0, -12 * 4096], yaw: trial == 1 ? -1000 : 0,
                        difficulty: difficulty, assets: assets, random: &random)
                    if trial >= 2 {
                        actor.state.control = ground ? .groundChase : .overheadChase
                        actor.state.clock.link(ground ? .walk : .run)
                    }
                    for tick in 0..<(hz * 5) {
                        guard [2, 3, 6, 7].contains(actor.control.rawValue) else { break }
                        let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
                        let z = actor.positionQ12.z
                        let player: SIMD3<Int>
                        switch trial {
                        case 0: player = [0, 0, -10 * 4096]
                        case 1: player = [tick < hz ? 4096 : 5400, 0, -10 * 4096]
                        case 2: player = [tick < hz ? 0 : 6800, 0, z + 2500]
                        default: player = [tick < hz * 2 ? 18500 : 0, 0, z + (tick >= 4 * hz ? 70000 : 11000)]
                        }
                        let trace = PursuitTrace(origin: actor.position, collision: street, actors: [])
                        let exit = HangedScratcher.ceilingExit(at: actor.positionQ12, material: 1)
                        actor.navigate(
                            player: player, trace: trace, blocked: trial == 3, canAttack: trial != 2,
                            exit: exit, delta: delta, random: &random)
                        let offset = actor.travel(delta: delta, gravity: delta * 98 / 10)
                        _ = actor.integrate(CombatMove(offset: offset, height: 0, material: 1))
                        actor.animate(delta: delta)
                        let clock = actor.clock, p = actor.positionQ12
                        let status = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                        let flags = (actor.airborne ? 1 : 0) | (actor.drop ? 2 : 0)
                        let row: [Int] = [
                            actor.control.rawValue, status, clock.key, clock.time, clock.alpha, actor.yaw,
                            p.x, p.y, p.z, actor.state.speed, actor.fallSpeed, actor.healthQ12, flags,
                            actor.targetHeading, actor.state.timer, (trial == 2 || actor.state.locked) ? 1 : 0,
                            Int(random.seed), actor.runLimit, actor.walkLimit,
                        ]
                        for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                    }
                    if trial < 2 { #expect(actor.state.locked && actor.control.rawValue == (ground ? 15 : 4)) }
                    if trial == 2 { #expect(!actor.state.locked) }
                }
                #expect(check == expected[index], "Ground \(ground) difficulty \(difficulty) at \(hz) Hz")
                index += 1
            }
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherVoice() throws {
    // EUR sharedFunc_800D3300_5_s00, both flags, repeated animation
    // keys, intermittent recoil and speed changes. Include each pitch,
    // latch, delay and RNG draw in order. A non-pitched call uses -1.
    let tracks = try ScratcherAssets(scratcherDisc()).tracks
    let expected: [UInt32] = [
        0x3fbdb2e9, 0xa41affa5, 0xa41affa5, 0xaa13ede0, 0xaa13ede0, 0xaa13ede0,
        0x972c76cc, 0x42226ecc, 0x42226ecc, 0x0e9f8776, 0x0e9f8776, 0x0e9f8776,
    ]
    var index = 0
    for hz in [25, 120] {
        for control in [1, 2, 3, 5, 6, 7] {
            var random = CombatRandom(), voice = ScratcherVoice()
            var check: UInt32 = 0
            var sounds: [CombatCue] = []
            for tick in 0..<1200 {
                let t = tick % 130
                let motion: ScratcherMotion
                let key: Int
                switch t {
                case 0...50:
                    motion = .wall
                    key = t
                case 51...55:
                    motion = .overheadStrike
                    key = 104
                case 56...89:
                    motion = .run
                    key = 267 + (t - 56) / 2 % 10
                default:
                    motion = .walk
                    key = 277 + (t - 90) / 2 % 16
                }
                let clock = ScratcherPlayback(motion, tracks: tracks, key: key)
                let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
                voice.update(
                    delta: delta, control: try #require(ScratcherState(rawValue: t > 110 ? 9 : control)), clock: clock,
                    speed: (tick * 417) % 15000, distance: tick < 80 ? 4000 : 32000,
                    airborne: control < 4, struck: tick % 101 < 2, hurt: tick % 71 == 0,
                    random: &random
                ) { cue, volume, pitch in
                    sounds.append(cue)
                    for x in [cue.rawValue, volume, pitch ?? -1] {
                        check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
                    }
                }
                for x in [voice.delay, voice.callDelay, voice.first, voice.second, Int(random.seed)] {
                    check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
                }
            }
            #expect(sounds.first == (control < 4 ? .clawOverhead : .clawGround))
            #expect(sounds.count == (hz == 25 ? 117 : 104))
            #expect(sounds.filter { $0 == .clawStep }.count == 92)
            #expect(check == expected[index], "Control \(control) at \(hz) Hz")
            index += 1
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherPose() throws {
    // Independent SLT.ANM decode. Multiply signed-byte matrices on the
    // parental chain and truncate to Q8 after each transform. Include
    // the inverted ceiling, a partly rotated drop and a skewed attack.
    let model = try ScratcherAssets(scratcherDisc()).model
    let rows: [(Int, Int, SIMD3<Int>, Int, Int, UInt32)] = [
        (222, 0, [0, -14745, 0], 0, 2048, 0x99206fd0),
        (232, 0, .zero, 0, 0, 0xdd44df10),
        (104, 1599, [128, -14745, 288], 330, 2048, 0x223ec910),
        (251, 705, [-317, -8043, 955], -799, 1054, 0xfd5e59b0),
        (124, 3457, [-244, 0, -1345], 1616, 0, 0x69eaf750),
    ]
    for (key, t, p, yaw, roll, expected) in rows {
        let sample = PoseSample(frame: key, next: key + 1, fraction: Float(t) / 4096)
        let pose = EnemyPose(model: model, sample: sample, position: p, yaw: yaw, roll: roll)
        var check: UInt32 = 0
        for i in 0..<20 {
            let v = pose.joint(i)
            for x in [v.x, v.y, v.z] { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
        }
        #expect(check == expected, "SLT key \(key)")
        let vertices = pose.positions(model: model)
        #expect(vertices.count == model.uvs.count)
        #expect(vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherObstacle() throws {
    let assets = try ScratcherAssets(scratcherDisc())
    let fence = StreetBarrier(start: [-8, -1], end: [8, -1], radius: 0, height: 4)
    let street = try combatStreet(walls: [fence])
    let player = SIMD3<Int>(0, 0, 7680)
    var random = CombatRandom()
    var actor = HangedScratcher(
        overhead: false, at: .zero, yaw: 0,
        difficulty: .normal, assets: assets, random: &random)
    actor.state.control = .groundChase
    actor.state.clock.link(.walk)
    let trace = PursuitTrace(origin: .zero, collision: street, actors: [])
    #expect(trace.wallToPlayer([0, -1.875]))
    for _ in 0..<280 {
        let contact = actor.advance(
            CombatStep(vCount: 132), player: player, box: .zero, canAttack: true,
            targeted: false, collision: street, others: [], random: &random)
        #expect(contact == nil && !actor.state.locked)
        #expect(actor.positionQ12.z < 4096)
    }
    #expect(actor.positionQ12.z > 0)
    let exit = HangedScratcher.ceilingExit
    #expect(exit(.zero, 1) && !exit(.zero, 7))
    #expect(exit([-62 * 4096, 0, -14 * 4096 - 1], 1))
    #expect(!exit([-62 * 4096, 0, -14 * 4096], 1))
    #expect(exit([-80 * 4096, 0, -89 * 4096], 1))
    #expect(!exit([-89 * 4096 - 1, 0, -89 * 4096], 1))
}

private extension CombatScene {
    var scratcher: HangedScratcher? {
        guard case .scratcher(let actor) = enemies.first else { return nil }
        return actor
    }
}

private func sewerPractice() throws -> World {
    let disc = try scratcherDisc()
    return try World(map: disc.map(.opening, loadStory: false), combatAssets: CombatAssets(disc))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherStreet() throws {
    var world = try sewerPractice()
    for preset in [CombatOpponents.scratcherCeiling, .scratcherGround] {
        let overhead = preset == .scratcherCeiling
        var baseline: [[Int]]?
        for hz in [120, 30] {
            world.reset(combatRules: CombatRules(opponents: preset))
            let start = try #require(world.combat?.scratcher)
            #expect(start.control.rawValue == (overhead ? 2 : 6) && start.healthQ12 == 350 * 4096)
            #expect(start.roll == (overhead ? 2048 : 0))
            #expect(start.positionQ12.y == (overhead ? -14745 : 0))
            let player = try #require(world.presentation.player)
            #expect(simd_length(SIMD2(start.position.x, start.position.z) - player.groundPosition) == 2)
            var trace: [[Int]] = [], sounds: [Int] = []
            var attack = false, release = false, hurt = false, damage = 0
            var remaining: Int?
            for tick in 1...hz * 6 {
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                guard let scene = world.combat, let actor = scene.scratcher else {
                    Issue.record("Lost SLT")
                    return
                }
                let p = actor.positionQ12, clock = actor.clock
                sounds += scene.sounds.map { $0.sample.id }
                if actor.state.locked {
                    #expect(actor.control.rawValue == (overhead ? 4 : 15))
                    attack = true
                } else if attack {
                    release = true
                }
                if scene.injury.pending > 0 {
                    damage = scene.injury.pending
                    remaining = scene.injury.health - 2 * damage
                    #expect(actor.sweep.finished && scene.injury.attacker == 0)
                    #expect((16 * 3584...16 * 4608).contains(damage))
                }
                if scene.injury.reacting {
                    if let hp = remaining {
                        #expect(scene.injury.health == hp)
                        remaining = nil
                    }
                    #expect(scene.injury.animation?.clip.keys == 718...732 && !scene.injury.headReaction)
                    hurt = true
                }
                if tick.isMultiple(of: hz / 30) {
                    trace.append([
                        p.x, p.y, p.z, actor.yaw, clock.key, clock.time, actor.control.rawValue, actor.state.timer,
                        scene.injury.health, scene.injury.pending, Int(scene.random.seed),
                    ])
                }
            }
            if let baseline { #expect(trace == baseline) } else { baseline = trace }
            #expect(attack && hurt)
            // The ceiling can release and acquire the group within the
            // same 30 Hz display frame. Inspect that latch at tick rate.
            if hz == 120 { #expect(release && remaining == nil) }
            #expect(sounds.contains(1578) && sounds.contains(overhead ? 1584 : 1579))
            #expect(sounds.contains(overhead ? 1329 : 1327))
            if hz == 120 { #expect(damage > 0) }
        }
        world.reset(combatRules: CombatRules(difficulty: .hard, opponents: preset))
        let hard = try #require(world.combat?.scratcher)
        #expect(hard.healthQ12 == 350 * 5529 && !hard.state.locked)
        #expect(world.combat?.hp == 100 && world.combat?.sounds.isEmpty == true)
    }
    world.reset(combatRules: CombatRules())
    #expect(world.combat?.scratcher == nil && world.combat?.status.enemies == 2)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherWeapons() throws {
    // Both shots and weapon sweeps use the current pose box. Trace a
    // complete knockdown, release and death at both display rates.
    var world = try sewerPractice()
    for preset in [CombatOpponents.scratcherCeiling, .scratcherGround] {
        let overhead = preset == .scratcherCeiling
        for arm in [Weapon.handgun, .rifle, .pipe] {
            var baseline: [[Int]]?
            for hz in [120, 30] {
                if arm == .pipe && hz == 30 { continue }
                world.reset(combatRules: CombatRules(opponents: preset))
                world.combatKey(.select(arm), down: true)
                world.combatKey(.aim, down: true)
                var trace: [[Int]] = [], sounds: [Int] = []
                var acquired = false, hit = false, fall = false, released = false
                var spray = false, mark = false
                for tick in 0..<(hz * (arm == .pipe ? 2 : 8)) {
                    if tick == hz * 2 / 5 { world.combatKey(.attack, down: true) }
                    if tick == hz * 3 {
                        world.combatKey(.attack, down: false)
                        world.combatKey(.aim, down: false)
                    }
                    world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                    guard let scene = world.combat, let actor = scene.scratcher else {
                        Issue.record("Lost SLT")
                        return
                    }
                    spray = spray || scene.effects.sprites.contains { !$0.smoke && $0.tile.palette == 6 }
                    mark = mark || scene.effects.stains.contains { $0.tile.palette == 6 }
                    acquired = acquired || scene.target == 0
                    hit = hit || (scene.status.hit && actor.healthQ12 < 350 * 4096)
                    fall = fall || actor.control.rawValue == (overhead ? 11 : 12)
                    released = released || (scene.target == nil && actor.healthQ12 == -1)
                    sounds += scene.sounds.map { $0.sample.id }
                    if (tick + 1).isMultiple(of: hz / 30) {
                        let p = actor.positionQ12
                        trace.append([
                            p.x, p.y, p.z, actor.roll, actor.clock.key, actor.control.rawValue, actor.healthQ12,
                            actor.down ? 1 : 0, scene.hp, scene.target ?? -1, Int(scene.random.seed),
                        ])
                    }
                }
                #expect(acquired && hit && spray, "\(preset) \(arm)")
                if arm == .pipe { continue }
                let actor = try #require(world.combat?.scratcher)
                #expect(fall && released && actor.recorded && mark)
                #expect(actor.positionQ12.y == 0 && !actor.airborne)
                #expect(!actor.state.locked && actor.control.rawValue == 13 && world.combat?.status.enemies == 0)
                #expect(sounds.contains(1580))
                if overhead { #expect(sounds.contains(1581)) }
                if let baseline { #expect(trace == baseline) } else { baseline = trace }
            }
        }
    }
}
