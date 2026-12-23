import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

private func checksum(_ bytes: some Sequence<UInt8>) -> UInt32 {
    bytes.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }
}

/// Red, green and blue of the texels under all corners of a model.
private func paint(_ model: CharacterModel) -> [Int] {
    let atlas = model.atlas
    return model.uvs.reduce(into: [0, 0, 0]) { sum, uv in
        let x = Int(uv.x * Float(atlas.atlasWidth)), y = Int(uv.y * Float(atlas.atlasHeight))
        for channel in 0..<3 { sum[channel] += Int(atlas.rgba[(y * atlas.atlasWidth + x) * 4 + channel]) }
    }
}

/// The four PAL overlays with the code of puppet_nurse.c. A separate reader found the tables from the code and took
/// the checksums: four rows of traits without their pointers, the sounds with the sounds of the keys, and pairs 1–22
/// of each kind.
@Test(.needsDisc)
func combatPuppetMaps() throws {
    let places: [(map: String, nurse: Int, doctor: Int, traits: Int, pairs: [Int])] = [
        ("MAP3_S03", 0x800c_fa70, 0x800c_facc, 0xc10c, [0xbe2c, 0xbb4c]),
        ("MAP3_S04", 0x800c_f934, 0x800c_f990, 0xb68c, [0xb3ac, 0xb0cc]),
        ("MAP3_S05", 0x800d_4508, 0x800d_4564, 0x1077c, [0x1049c, 0x101bc]),
        ("MAP7_S01", 0x800d_392c, 0x800d_3988, 0x161b0, [0x15ed0, 0x15bf0]),
    ]
    let disc = try TestDisc.library()
    for place in places {
        let map = try disc.file("VIN/\(place.map).BIN")
        #expect(map.u32(0x1d8) == place.nurse && map.u32(0x1e0) == place.doctor, "\(place.map)")

        var tables = Data()
        for row in 0..<4 {
            let start = place.traits + 52 * row
            tables += map[start..<(start + 36)] + map[(start + 40)..<(start + 52)]
        }
        tables += map[(place.traits + 0xd0)..<(place.traits + 0xd0 + 0x58 + 0x244)]
        #expect(checksum(tables) == 0xd795_6149, "\(place.map)")
        #expect(place.pairs.map { checksum(map[($0 + 32)..<($0 + 23 * 32)]) } == [0x6f61_9aa5, 0xffdf_5372])
    }
}

/// The same rows as a separate reader prints them. A Nurse's kind is her palette.
@Test(.needsDisc)
func combatPuppetAssets() throws {
    let disc = try TestDisc.library()
    let nurse = try PuppetAssets(disc, species: .nurse), doctor = try PuppetAssets(disc, species: .doctor)
    #expect(
        doctor.traits.map(\.health) == [3_072_000] && nurse.traits.map(\.health) == [1_638_400, 2_662_400, 3_276_800])
    #expect(
        doctor.traits.map(\.stagger) == [1_228_800] && nurse.traits.map(\.stagger) == [1_433_600, 614_400, 1_433_600])
    #expect(nurse.traits.map(\.sight) == [4096, 4096, 6144] && doctor.traits.map(\.scale) == [4485])
    #expect(nurse.traits.map(\.push) == [30720, 30720, 30720] && doctor.traits.map(\.push) == [20480])

    #expect(nurse.voice.map(\.cue.id) == [1506, 1507, 1508, 1509, 1510, 1511, 1512, 1512, 1519])
    #expect(nurse.voice.map(\.volume) == [128, 128, 128, 128, 160, 255, 128, 128, 128])
    #expect(doctor.voice.map(\.cue.id) == [1513, 1514, 1515, 1516, 1517, 1518, 1512, 1512, 1519])
    #expect(doctor.voice.map(\.volume) == [128, 128, 128, 128, 168, 255, 128, 128, 128])

    let map = try disc.file("VIN/MAP3_S03.BIN")
    for offset in [0x1d8, 0x1e0, 0xc10c + 0x20, 0xc10c + 0x24, 0xc1dc] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try PuppetAssets.validate(mutated) }
    }
}

/// PAL PRS and PRSD, walked by a separate reader: triangles without the two heads and the two necks that the look
/// hides, and the sums of red, green and blue under all their corners in the palettes of the look. No packet is
/// semitransparent, and no palette has the STP bit.
@Test(.needsDisc)
func combatPuppetModels() throws {
    let disc = try TestDisc.library()
    let nurse = try PuppetAssets(disc, species: .nurse), doctor = try PuppetAssets(disc, species: .doctor)
    let colors: [[Int]] = [
        [132072, 112387, 98569],
        [130439, 111508, 95846],
        [133602, 114762, 88800],
        [137784, 117726, 100787],
        [136140, 116828, 98117],
        [139303, 120082, 91071],
        [134092, 114315, 99052],
        [132425, 113364, 96353],
        [135588, 116618, 89307],
    ]
    var names: Set<String> = []
    for (head, triangles) in [610, 606, 598].enumerated() {
        for palette in 0..<3 {
            let model = nurse.model(PuppetLook(head: head, palette: palette))
            #expect(model.triangles == triangles && !model.translucent && !model.masked, "\(head) \(palette)")
            #expect(paint(model) == colors[head * 3 + palette], "\(head) \(palette)")
            names.insert(model.name)
        }
    }

    let model = doctor.model(PuppetLook(head: 0, palette: 0))
    names.insert(model.name)
    #expect(model.triangles == 586 && !model.translucent && !model.masked && names.count == 10)
    #expect(paint(model) == [125833, 103015, 81483])
}

/// HB_M3S03, 156 bytes a key. The rows of the hold are in the table at header 0x3c with their pairs at 0x38.
@Test(.needsDisc)
func combatTorsoHoldClips() throws {
    let disc = try TestDisc.library()
    let bank = try PuppetAssets(disc, species: .nurse).harryBank
    let rows: [(ClosedRange<Int>, UInt32)] = [
        (790...824, 0xd3a5_cd89), (825...858, 0x6ba9_66b9), (859...892, 0x95e6_b6ca), (893...926, 0x2548_8593),
    ]
    for (keys, expected) in rows {
        #expect(checksum(bank[((keys.lowerBound - 676) * 156)..<((keys.upperBound - 675) * 156)]) == expected)
    }

    // Status, first and last key of the first hold, its pair's rates and handler.
    let map = try disc.file("VIN/MAP3_S03.BIN"), table = 0xba94 + 6 * 8, pair = 0xb884 + 6 * 32
    for offset in [0x38, 0x3c, table, table + 4, table + 6, pair + 8, pair + 14, pair + 16, pair + 24, pair + 30] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try PuppetAssets.validateHold(mutated) }
    }
}
