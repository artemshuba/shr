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
