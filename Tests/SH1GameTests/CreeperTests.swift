import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func creeperDisc() throws -> Library {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    return try Library(url: URL(fileURLWithPath: path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperAssets() throws {
    let disc = try creeperDisc()
    let bank = try CreeperAssets(disc)
    #expect(bank.model.name == "COC")
    #expect(bank.model.frameCount == 132 && bank.model.jointCount == 26)
    #expect(bank.model.triangles == 170)
    #expect(bank.model.atlas.width == 128 && bank.model.atlas.height == 128)
    #expect(bank.model.atlas.palettes == 4)
    // PAL MAP5_S00 +0x106dc. Independent little-endian reads at
    // pair offsets 28,30,8,24 and 22, sentinel pair zero skipped.
    var check: UInt32 = 0
    for m in CreeperMotion.allCases {
        let t = bank.tracks[m]
        for x in [m.rawValue,t.keys.lowerBound,t.keys.upperBound,t.link,t.rate,t.next?.rawValue ?? -1] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
        }
    }
    #expect(check == 0x6c2d0bce)
    #expect(bank.tracks[.windup].next == .attack && bank.tracks[.attack].next == .recover)
    #expect(bank.tracks[.attack].keys == 4...14 && bank.tracks[.recover].next == .walk)
    let map = try disc.file("VIN/MAP5_S00.BIN")
    for offset in [0x1c4,0xa2ec,0xc0b0,0xbb08,0xbb2c,0x15d0,0xa9dc,0xc13c,0xc234,0xc3e0] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try CreeperAssets.validate(mutated) }
    }
    #expect(throws: FormatError.self) { try CreeperAssets.validate(map.prefix(0x1091c + 30*20 - 1)) }
    var mutated = map
    mutated[0x106dc + 2*32 + 22] = 9
    #expect(throws: FormatError.self) { try EnemyTracks<CreeperMotion>(mutated,at: 0x106dc,frames: 132) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperClock() throws {
    let tracks = try CreeperAssets(creeperDisc()).tracks
    // ae9ba34 EUR Creeper_AnimUpdate and Anim_BlendLinear / PlayLoop /
    // PlayOnce. Original C reads the PAL rows, BonesUpdate records the
    // two source keys and interpolation. The link start is signed (−1).
    // Active rows start on the first
    // key. All blends start at idle 94. Each sequence runs at both rates.
    let expected: [UInt32] = [
        0x8cdb8f30,0x98ccbea6,0xe9fdad5f,0x9b6b8289,0xf8d50913,0xed7eb460,
        0xd3d2cdc3,0x076b1060,0x6184ad0a,0xc2d093f7,0x9c223903,0x44c02081,
        0xa7e41c28,0xdc0d84ab,0x8c492f33,0xd8cbf40e,0xb8b55ad8,0xf101012e,
        0xf61335ff,0x00baf26f,0x9c4d7601,0x857563e6,0x413c83eb,0x801add8c,
        0xfe6cef9a,0x46de4796,0xdd22b168,0x7f179640,0x48439c08,0x9903f240,
        0xefa67912,0x54a3697c,0x6a2d141e,0xd1274b57,
    ]
    for status in 2...35 {
        let motion = try #require(CreeperMotion(rawValue: status / 2))
        var check: UInt32 = 0
        for frequency in [25,120] {
            var clock = EnemyPlayback(status.isMultiple(of: 2) ? .idle : motion, tracks: tracks)
            if status.isMultiple(of: 2) { clock.link(motion) }
            for tick in 0..<96 {
                let delta = ((tick+1)*4096)/frequency - (tick*4096)/frequency
                clock.advance(delta: delta, tracks: tracks)
                let row = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                let sample = clock.sample
                for v in [row,clock.key,clock.time,clock.alpha,sample.frame,sample.next,Int(sample.fraction*4096)] {
                    check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
                }
            }
        }
        #expect(check == expected[status-2])
    }
}
