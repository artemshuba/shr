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
    for offset in [0x13b4,0x7828,0x784c,0x9008,0x9048] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try ScratcherAssets.validate(mutated) }
    }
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
