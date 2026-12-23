import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

private func checksum(_ bytes: some Sequence<UInt8>) -> UInt32 {
    bytes.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }
}

/// The three PAL overlays with Larval Stalkers. A separate reader found the tables from the code and took the
/// checksums: 19 animation pairs, then 91 collision rows.
@Test(.needsDisc)
func combatLarvalStalkerMaps() throws {
    let places: [(map: String, update: Int, pairs: Int)] = [
        ("MAP1_S00", 0x800d_0db0, 0x110b8), ("MAP1_S01", 0x800d_0350, 0x10d74), ("MAP6_S04", 0x800d_1db8, 0x1eb58),
    ]
    let disc = try TestDisc.library()
    for place in places {
        let map = try disc.file("VIN/\(place.map).BIN"), shapes = place.pairs + 19 * 32
        // Groups at +0x24c, update pointers from +0x198 by character ID.
        #expect((0..<4).contains { map.u8(0x24c + $0) == 6 } && map.u32(0x198 + 4 * 6) == place.update)
        #expect(checksum(map[place.pairs..<shapes]) == 0xe87d_a756, "\(place.map)")
        #expect(checksum(map[shapes..<(shapes + 91 * 20)]) == 0x1c89_187c, "\(place.map)")
    }

    var map = try disc.file("VIN/MAP1_S00.BIN")
    try LarvalStalkerAssets.validate(map)
    map[0x1b0] ^= 1
    #expect(throws: FormatError.self) { try LarvalStalkerAssets.validate(map) }
}

/// PAL CLD1, walked by a separate reader: triangles, and the sums of red, green and blue under all their corners. It
/// darkens what is behind it, like the Stalker.
@Test(.needsDisc)
func combatLarvalStalkerModel() throws {
    let model = try LarvalStalkerAssets(TestDisc.library()).model, atlas = model.atlas
    let paint = model.uvs.reduce(into: [0, 0, 0]) { sum, uv in
        let x = Int(uv.x * Float(atlas.atlasWidth)), y = Int(uv.y * Float(atlas.atlasHeight))
        for channel in 0..<3 { sum[channel] += Int(atlas.rgba[(y * atlas.atlasWidth + x) * 4 + channel]) }
    }
    #expect(model.triangles == 158 && model.translucent && model.masked)
    #expect(paint == [36275, 21577, 16286] && model.motionPath == "ANIM/CLD1.ANM")
}
