import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets

/// PAL MAP3_S03. A separate reader found the table from the code of the update and took the checksum of its fifteen
/// animation pairs.
@Test(.needsDisc)
func combatBloodsuckerMap() throws {
    var map = try TestDisc.library().file("VIN/MAP3_S03.BIN")
    let pairs = 0xc4b8..<(0xc4b8 + 15 * 32)
    let checksum = map[pairs].reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }

    // Groups at +0x24c, update pointers from +0x198 by character ID.
    #expect((0..<4).contains { map.u8(0x24c + $0) == 21 } && map.u32(0x198 + 4 * 21) == 0x800d_2704)
    #expect(checksum == 0x5566_ab59)

    try BloodsuckerAssets.validate(map)
    map[0x1ec] ^= 1
    #expect(throws: FormatError.self) { try BloodsuckerAssets.validate(map) }
    #expect(throws: FormatError.self) { try BloodsuckerAssets.validate(map.prefix(pairs.upperBound - 1)) }
}

/// PAL ROD, walked by a separate reader: triangles, and the sums of red, green and blue under all their corners.
/// Its row of CHARA_FILE_INFOS asks for subtractive blending, but no polygon has the bit that turns blending on.
/// All 48 colors of the palettes have the STP bit, FX-06.
@Test(.needsDisc)
func combatBloodsuckerModel() throws {
    let model = try BloodsuckerAssets(TestDisc.library()).model, atlas = model.atlas
    let paint = model.uvs.reduce(into: [0, 0, 0]) { sum, uv in
        let x = Int(uv.x * Float(atlas.atlasWidth)), y = Int(uv.y * Float(atlas.atlasHeight))
        for channel in 0..<3 { sum[channel] += Int(atlas.rgba[(y * atlas.atlasWidth + x) * 4 + channel]) }
    }
    #expect(model.triangles == 262 && !model.translucent && model.masked)
    #expect(paint == [24541, 15400, 9660] && model.motionPath == "ANIM/ROD.ANM")
}
