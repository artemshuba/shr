import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets

/// PAL MAP1_S05. A separate reader took the checksums of the fifteen animation pairs, and of the points of the outline
/// and of the drool.
@Test(.needsDisc) func combatSplitHeadMap() throws {
    var map = try TestDisc.library().file("VIN/MAP1_S05.BIN")
    func checksum(_ range: Range<Int>) -> UInt32 { map[range].reduce(0) { $0 &* 31 &+ UInt32($1) } }
    #expect(map.u32(0x198 + 4 * 14) == 0x800d_1608)
    #expect(checksum(0xc600..<0xc600 + 30 * 16) == 0x5089_768b)
    #expect(checksum(0xc808..<0xc958 + 36) == 0x56d9_3b16)

    try SplitHeadAssets.validate(map)
    map[0x1d0] ^= 1
    #expect(throws: FormatError.self) { try SplitHeadAssets.validate(map) }
}

@Test(.needsDisc) func combatSplitHeadAssets() throws {
    let boss = try TestDisc.combatAssets().splitHead
    #expect(boss.model.jointCount == 25 && boss.model.frameCount == 202)
    #expect(boss.hull[0] == [31, 30, 93] && boss.hull[4] == [209, 190, -114])
    #expect(boss.strands.allSatisfy { boss.droolSpots[$0.from].joint < 20 || boss.droolSpots[$0.to].joint < 20 })
}

/// SD_Call(4731), Harry in the jaws.
@Test(.needsDisc) func combatSplitHeadScream() throws {
    // Row 635 of gSDXATable is 273 frames of 1/60 s long. The sectors of the voice are a little longer.
    let wave = try TestDisc.library().voice(command: 4731), bytesPerSecond = Double(wave.u32(28))
    #expect(wave.prefix(4) == Data("RIFF".utf8) && wave.u32(24) == 37800)
    let seconds = Double(wave.count - 44) / bytesPerSecond
    #expect((4.3...4.9).contains(seconds), "\(seconds)")
}
