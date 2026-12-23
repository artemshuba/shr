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
        for x in [motion.rawValue,t.keys.lowerBound,t.keys.upperBound,t.link,t.rate,t.next?.rawValue ?? -1] {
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
    for offset in [0x13b4,0x7828,0x784c,0x9008,0x9048,0x9690,0x9778,0x99e8,0x9af8] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try ScratcherAssets.validate(mutated) }
    }
    #expect(throws: FormatError.self) { try ScratcherAssets.validate(map.prefix(0xff20 + 99*20 - 1)) }
    var mutated = map
    mutated[0xfbc0 + 5*32 + 22] = 9
    #expect(throws: FormatError.self) { try EnemyTracks<ScratcherMotion>(mutated,at: 0xfbc0,frames: 293) }
    #expect(throws: FormatError.self) { try EnemyTracks<ScratcherMotion>(map.prefix(0xff1f),at: 0xfbc0,frames: 293) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatScratcherClock() throws {
    // EUR ae9ba34 hanged_scratcher.c 1169–1302, hanged_scratcher.h
    // 73–126 and anim.c 213–400. Each entry folds 96 ticks at 25 Hz
    // then 96 at 120 Hz, starting afresh in the same raw status.
    // Entrance trigger goes high on tick 3. Fall rate resumes at 20.
    let tracks = try ScratcherAssets(scratcherDisc()).tracks
    let normal: [UInt32] = [
        0x349ee9a4,0x251b9600,0x0c7be7e4,0x6b0c0075,0x70263009,0x214f7405,
        0xbd19ffb4,0x94629f43,0xb94607c7,0x19822e62,0x2edf7a83,0x3f127ef4,
        0x695150c2,0x3c3e19fb,0xd87d65d1,0x2e93cc92,0x1f0bbf5a,0xa8d64c29,
        0xa34c64aa,0x29372d68,0x58ebed9f,0x62b3fe80,0x1e0c6f03,0x0f40fbef,
        0x1d5b45de,0x6ce297fb,0x78b97222,0x17685a7a,0xfcad3f3c,0xdd5546f3,
        0x72533d90,0x2da5234e,0x3ef45e32,0xbfae705f,0x1a0feadf,0xf00e48b9,
        0x5b87a182,0x7051bc00,0x1e98de02,0x65466c00,0xb855e9b4,0x3ee6aa0d,
        0xb6fb2275,0xeb7494ca,0x0103bec4,0xd4b11b65,0x28845800,0xe23ad800,
        0x5f513000,0x2c35b000,0x63b1bc00,0xda00bc00
    ]
    for difficulty in CombatDifficulty.allCases {
        var expected = normal
        if difficulty == .easy { expected[8...9] = [0x12eb2867,0x55567009] }
        if difficulty == .hard { expected[6...9] = [0xc30e2836,0x0b6fbd18,0xf938bf37,0x45c04043] }
        for status in 2...53 {
            let m = status / 2
            let motion = try #require(ScratcherMotion(rawValue: m))
            var check: UInt32 = 0
            let control = m <= 3 ? 14 : (m == 14 ? 1 : (m == 15 ? 5 : 7))
            for frequency in [25,120] {
                var clock = ScratcherPlayback(status.isMultiple(of: 2) ? .groundIdle : motion,tracks: tracks)
                if status.isMultiple(of: 2) { clock.link(motion) }
                for tick in 0..<96 {
                    let delta = ((tick+1)*4096)/frequency - (tick*4096)/frequency
                    let driver = ScratcherDriver(control: control,difficulty: difficulty,speed: (600*tick)%15117,
                                                 turned: tick > 0 && tick.isMultiple(of: 4),
                                                 fallRate: tick < 20 ? 0 : 49152,triggered: tick >= 3)
                    clock.advance(delta: delta,driver: driver,tracks: tracks)
                    let row = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                    let sample = clock.sample
                    for v in [row,clock.key,clock.time,clock.alpha,sample.frame,sample.next,Int(sample.fraction*4096)] {
                        check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
                    }
                }
            }
            #expect(check == expected[status-2], "SLT raw status \(status), \(difficulty)")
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
        0x2309a03e,0x6394316e,0x2309a03e,0x6394316e,0xeebea703,0x6ba440b1,
        0xa7f62190,0x087b1a10,0xdb084f1c,0xfdba11bf,0xc22b9d36,0x1c93e96a
    ]
    var index = 0
    for control in [4,15] {
        for difficulty in CombatDifficulty.allCases {
            for hz in [25,120] {
                var check: UInt32 = 0
                let overhead = control == 4
                for (yaw,distance) in [(0,1536),(512,30000),(-512,5400)] {
                    var random = CombatRandom()
                    var clock = ScratcherPlayback(overhead ? .overheadIdle : .groundIdle, tracks: tracks)
                    clock.link(overhead ? .overheadStrike : .groundStrike)
                    var state = ScratcherControl(control: control, clock: clock, yaw: yaw, locked: true)
                    let start = SIMD3<Int>(0, overhead ? -14745 : -512, 0)
                    var first: Int?, last: Int?, release: Int?
                    for tick in 0..<(hz * 10) {
                        if state.control != control { break }
                        let delta = (tick+1)*4096/hz - tick*4096/hz
                        let request = state.strike(from: start, at: [0,0,distance], delta: delta, random: &random)
                        if request != nil { first = first ?? tick; last = tick }
                        if !state.locked && release == nil { release = tick }
                        let status = state.clock.motion.rawValue * 2 + (state.clock.active ? 1 : 0)
                        let row: [Int] = [state.control,status,state.clock.time,state.yaw,state.speed,state.timer,
                                          request?.kind.rawValue ?? 0,request?.aim.yaw ?? 0,request?.aim.pitch ?? 0,
                                          request?.origin.y ?? 0,state.locked ? 1 : 0,Int(random.seed)]
                        for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
                        let driver = ScratcherDriver(control: state.control,difficulty: difficulty,speed: state.speed)
                        state.clock.advance(delta: delta, driver: driver, tracks: tracks)
                    }
                    if difficulty == .normal && hz == 25 && yaw == 0 {
                        #expect(first == (overhead ? 10 : 12))
                        #expect(last == (overhead ? 12 : 19))
                        #expect(release == (overhead ? 120 : 37))
                    }
                    #expect(!state.locked && state.control == (overhead ? (distance > 24576 ? 3 : 2) : 7))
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
    for kind in [ScratcherStrike.Kind.overhead,.ground] {
        let overhead = kind == .overhead
        var hits = 0, errors = 0
        for z in 0..<8192 {
            let pitch = overhead ? CombatAngles.angle((z >> 6) << 6, 1434) : 1024
            let strike = ScratcherStrike(kind: kind, origin: [0,overhead ? -5939 : -3276,0],
                                         aim: CombatAngles(yaw: 0, pitch: pitch), offset: overhead ? 6 : 8)
            let target = BodyVolume.harry(CombatSpace.world([0,0,z]))
            var sweep = MeleeSweep()
            let result = strike.contact(&sweep, eye: [0,1.5,0], player: target, collision: street)
            let expected = (overhead ? 0...2332 : 696...6266).contains(z)
            if (result != nil) != expected { errors += 1 }
            if result != nil { hits += 1 }
            if z == 1536 {
                let contact = try #require(result?.contacts.first)
                let point = CombatSpace.native(contact.point)
                #expect(point == (overhead ? [0,-5030,971] : [0,-3276,2479]))
                #expect(result?.impulse == .zero)
                var random = CombatRandom()
                let amount = random.damageQ12(kind.attack.damage)
                #expect(amount == 66048)
                let repeatHit = strike.contact(&sweep, eye: [0,1.5,0], player: target, collision: street)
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
        0xe14fd356,0xb2213680,0x70bfcc56,0xccc6dee8,0xf225a55d,0x3992d986,
        0x4820f446,0xf41c279e,0xcf35c81f,0xffaf00d5,0xe6bd127e,0xb15547c5,
        0xf9960baa,0x5aeb2d97,0x820eb9b0,0xb0de10f3,0x4198b36b,0x7d115724,
        0x3e42e4c0,0x3160b240,0x9912d7bb,0xadc73e1d,0x8ea6e13d,0x9aee6940,
        0x9aee6940,0x9aee6940
    ]
    var count = 0
    for motion in ScratcherMotion.allCases {
        let keys = assets.tracks[motion].keys
        var check: UInt32 = 0
        for active in [false,true] {
            for key in keys.lowerBound..<(active ? keys.upperBound : keys.lowerBound+1) {
                for tag in [0,9,17,19,21,23,31,33,37] {
                    for alpha in stride(from: 0, to: 4096, by: 1001) {
                        let hull = ScratcherHull(motion: motion, active: active, frame: key, fraction: alpha,
                                                previous: tag, assets: assets)
                        let cylinder = hull.cylinder(at: .zero, yaw: (key*17 + alpha) & 4095)
                        let box = try #require(cylinder.inner)
                        let c = CombatSpace.native(box.center)
                        let o = CombatSpace.native([cylinder.point.x,0,cylinder.point.y])
                        let q = GroanerMovement.q
                        let row = [hull.previous,-q(box.top),-q(cylinder.bottom),-q(box.bottom),c.y,
                                   q(cylinder.radius),q(box.radius),c.x,c.z,o.x,o.z]
                        for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                        count += 1
                    }
                }
            }
        }
        #expect(check == expected[motion.rawValue-1], "SLT collision, motion \(motion)")
    }
    #expect(count == 14670)
}
