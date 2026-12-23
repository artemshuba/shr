import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func romperDisc() throws -> Library {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    return try Library(url: URL(fileURLWithPath: path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperAssets() throws {
    let disc = try romperDisc()
    let bank = try RomperAssets(disc)
    #expect(bank.model.name == "JACK")
    #expect(bank.model.frameCount == 163 && bank.model.jointCount == 16)
    // PAL overlay pairs 1...21, independent reads from +0x2339c.
    var check: UInt32 = 0
    for m in RomperMotion.allCases {
        let t = bank.tracks[m]
        for x in [m.rawValue,t.keys.lowerBound,t.keys.upperBound,t.link,t.rate,t.next?.rawValue ?? -1] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
        }
    }
    #expect(check == 0x924d8938 && bank.tracks[.walk].keys == 147...162)
    #expect(bank.tracks[.release].next == .recover && bank.tracks[.recover].next == .crouch)
    let map = try disc.file("VIN/MAP2_S02.BIN")
    for offset in [0x1c8,0x1d15c,0x1e8dc,0x1e914,0x1f048,0x1f04c,0x1f0e4,0x1f5c0,0x23670,0x1fb50] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try RomperAssets.validate(mutated) }
    }
    for offset in [0x233bc,0x23430,0x235c8,0x2364e] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) {
            try EnemyTracks<RomperMotion>(mutated,at: 0x2339c,frames: 163)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperHull() throws {
    // EUR Romper_CollisionUpdate + Chara_CollisionShapeOffsetsUpdate.
    // Once rows link at the terminal key. Loop rows include that key.
    let assets = try RomperAssets(romperDisc())
    let expected: [UInt32] = [
        0x9cb39507,0xc7107b37,0xfec8e57e,0x256e95a4,0x01550be7,0xc7feeab9,
        0xf620293f,0x70b58ed0,0x2e513203,0x25c9788b,0x5ea82cf3,0xfaa58511,
        0xa85b2fbc,0xfda85ce2,0xea0b5c5c,0x69adb611,0x04a8b080,0x70d2f4c7,
        0xc79d7960,0xc79d7960,0xb9ca8020
    ]
    var count = 0
    for motion in RomperMotion.allCases {
        let t = assets.tracks[motion]
        var check: UInt32 = 0
        for active in [false,true] {
            let stop = active ? t.keys.upperBound + (t.next == nil ? 1 : 0) : t.keys.lowerBound+1
            for key in t.keys.lowerBound..<stop {
                for alpha in stride(from: 0, to: 4096, by: 1001) {
                    let hull = RomperHull(motion,active: active,frame: key,fraction: alpha,assets: assets)
                    let cylinder = ActorCylinder(position: .zero,yaw: (key*17 + alpha)&4095,shape: hull.shape)
                    let box = try #require(cylinder.inner)
                    let c = CombatSpace.native(box.center)
                    let o = CombatSpace.native([cylinder.point.x,0,cylinder.point.y])
                    let q = GroanerMovement.q
                    let row = [hull.keepsAttack ? 1 : 0,-q(box.top),-q(cylinder.bottom),-q(box.bottom),c.y,
                               q(cylinder.radius),q(box.radius),c.x,c.z,o.x,o.z]
                    for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                    count += 1
                }
            }
        }
        #expect(check == expected[motion.rawValue-1], "JACK collision, motion \(motion)")
    }
    #expect(count == 1170)
}

// MAP2_S02 playback and both native drive tables. Feed four seconds
// to each incoming status at each rate. Compare keys, transforms,
// remapped phase, post-landing speed, takeoff impulses and group flags.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatRomperClock() throws {
    let assets = try RomperAssets(romperDisc())
    let expected: [UInt32] = [
        0xa9086b8c,0x96dfe8ea,0xc97ea0c5,0x8f159ef8,0xa255693b,0x8f19c853,
        0x47a48589,0x35f6eddf,0xea6b5462,0xfe4e3a1a,0x38d4cc14,0x230ea128,
        0xde103cc2,0x571cfabf,0x407130f6,0x29b417ae,0x02bad6b8,0x672f9e57,
        0xfd993ed6,0x386926ea,0xaaa36c7f,0x830955f5,0xd0e4cbc8,0x193433e7,
        0x0ef07bb1,0x679f57c3,0x1cb3af19,0x6727f102,0x7d58eb24,0xc9fefcdc,
        0x4f595823,0x354a37ea,0x7432696a,0x41c6ca7f,0x9d525e6a,0x218eba20,
        0xfc7f4d64,0x82435f42,0x885c0648,0xd86cd94f,0xaf65c57b,0x41170bf6,
        0xac18eae1,0xa8b689e0,0xb68ccbbd,0x4568e93b,0x00a5f4d9,0xc8d3127a,
        0x711c4e1b,0x19c8cf17,0x4cc85455,0x540360dc,0x6a900fe1,0x634ac420,
        0x0041cda0,0xb7763afc,0x8a77cde5,0xf1656660,0xe2e70b61,0x720077e5,
        0x850b3361,0x63295804,0x0d91b05b,0x5c9dd490,0x5b2ed141,0xa037e2bc,
        0x959fc165,0x93b10fc0,0x4db81628,0xeaf780a8,0x7dfdb03e,0x53dde039,
        0xba956099,0x33a414e0,0x3e2068e0,0x8e683803,0xd61300e0,0x5ca9d93a,
        0xc98cf568,0xf6cc0485,0x2cd38f0b,0xb96bdec4,0x0ecbecda,0xf9ccae18
    ]
    for hz in [25,120] {
        for status in 2...43 {
            let m = try #require(RomperMotion(rawValue: status/2))
            var a = RomperControl(yaw: 0,assets: assets)
            a.control = m == .miss ? 5 : m == .walk ? 2 : 3
            a.locked = true
            a.entry = m == .creep ? 2 : m == .startRun ? (status == 38 ? 18 : 7) : 0
            if status%2 == 0 { a.clock.link(m) }
            else {
                a.clock = RomperPlayback(m, tracks: assets.tracks)
                if status == 39 { a.clock.resume(.startRun,time: 116*4096) }
            }
            var check: UInt32 = 0
            for tick in 0..<(hz*4) {
                let dt = ((tick+1)*4096)/hz - tick*4096/hz
                a.yaw = (tick%90<45 ? tick : 90-tick)*17
                if a.clock.active {
                    switch a.clock.motion {
                    case .walk: a.walkCycle(assets)
                    case .run,.turnRight,.turnLeft: a.runCycle(assets)
                    case .creep: a.speed = 6000 + tick*37
                    default: break
                    }
                }
                if tick%10 == 0 { a.fallSpeed = 0 }
                a.animate(delta: dt, assets: assets)
                let clock = a.clock
                let sample = clock.sample
                let state = clock.motion.rawValue*2 + (clock.active ? 1 : 0)
                let data = [a.control,state,clock.time,clock.key,clock.alpha,sample.frame,sample.next,
                            Int(sample.fraction*4096),a.speed,a.fallSpeed,a.phase,a.drive,a.entry,a.runRate,
                            a.twist,a.locked ? 1 : 0,a.locked ? 3 : 0]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == expected[(hz == 25 ? 0 : 42) + status - 2])
        }
    }
}
