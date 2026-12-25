import Foundation
import SH1TestSupport
import Testing
@testable import SH1Assets

@Test func catalogRejectsAnotherProgram() {
    #expect(throws: FormatError.self) { try SoundCatalog(GameProgram(Data())) }
    #expect(throws: FormatError.self) { try SoundCatalog(GameProgram(Data(count: 0x90000))) }
    #expect(throws: FormatError.self) { try SoundCatalog.MapHeader(overlay: Data(count: 0x18)) }
}

// The map headers of the reference, src/maps/*/header.c at decompilation revision ae9ba34, and the PAL overlays.
// Nil stands for BgmCmd_UpdateTrack.
@Test(.needsDisc)
func everyMapNamesItsSounds() throws {
    let headers: [String: (song: Int?, ambience: Int)] = [
        "0_S00": (3, 2), "0_S01": (nil, 3), "0_S02": (6, 11),
        "1_S00": (18, 5), "1_S01": (18, 6), "1_S02": (11, 7), "1_S03": (11, 8), "1_S04": (3, 11), "1_S05": (26, 9),
        "1_S06": (8, 10),
        "2_S00": (6, 11), "2_S01": (27, 12), "2_S02": (6, 13), "2_S03": (3, 11), "2_S04": (38, 14),
        "3_S00": (16, 15), "3_S01": (16, 16), "3_S02": (nil, 17), "3_S03": (2, 18), "3_S04": (2, 19),
        "3_S05": (19, 20), "3_S06": (nil, 21),
        "4_S00": (3, 11), "4_S01": (24, 22), "4_S02": (17, 23), "4_S03": (33, 24), "4_S04": (32, 25),
        "4_S05": (13, 26), "4_S06": (3, 11),
        "5_S00": (28, 27), "5_S01": (7, 28), "5_S02": (nil, 29), "5_S03": (7, 30),
        "6_S00": (20, 31), "6_S01": (nil, 32), "6_S02": (21, 33), "6_S03": (12, 34), "6_S04": (37, 35),
        "6_S05": (3, 11),
        "7_S00": (10, 36), "7_S01": (nil, 37), "7_S02": (nil, 38), "7_S03": (35, 39),
    ]
    #expect(headers.count == 43)

    let library = try TestDisc.library()
    for (map, expected) in headers {
        let header = try SoundCatalog.MapHeader(overlay: library.file("VIN/MAP\(map).BIN"))
        #expect(header.song == expected.song && header.ambience == expected.ambience, "MAP\(map)")
    }
}

// An independent Python reader found these files and rows.
@Test(.needsDisc)
func catalogFindsEverySongAndBank() throws {
    let library = try TestDisc.library(), catalog = try library.soundCatalog()
    let names =
        ("A2 B B2 C C2 D D2 E E2 F F2 G G2 H2 I J J2 K K2 L M N O P Q R S T T2 U V W2 X Y Z Z2 H Z3 Z4 UFO")
        .split(separator: " ")
    try #require(names.count == SoundCatalog.songs.count)
    for (number, name) in zip(SoundCatalog.songs, names) {
        let song = try catalog.song(number)
        #expect(try library.file(atSector: song.score) == library.file("SND/\(name).KDT"), "Song \(number)")
        #expect(try library.file(atSector: song.bank) == library.file("SND/\(name).VAB"), "Song \(number)")
    }
    let layers = [
        3: [0, 2, 2, 2, 0, 4, 3, 6, 6, 5, 6, 1, 1, 1, 0], 9: [Int](repeating: 0, count: 15),
        40: [0, 1, 1, 2, 2, 3, 3, 4, 5, 6, 7, 0, 0, 0, 0], 41: [0, 1, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ]
    for (number, expected) in layers { #expect(try catalog.song(number).channelLayers == expected) }

    let depths = [
        nil, 20, 10, 20, 40, 40, 60, 60, 60, 20, 20, 20, 20, 20, 40, 40, 60, 60, 60, 60, 40, 20, 20, 60, 60, 60, 120,
        20, 10, 20, 60, 20, 20, 120, 20, 20, 40, 40, 40,
    ]
    #expect(try SoundCatalog.ambiences.map { try catalog.ambience($0).reverbDepth } == depths)
    for (number, name) in [2: "MAP000", 4: "MAP001_2", 14: "MAP201", 25: "MAP304", 39: "MAP703"] {
        #expect(try library.file(atSector: catalog.ambience(number).bank) == library.file("SND/\(name).VAB"))
    }
    #expect(throws: FormatError.self) { try catalog.song(1) }
    #expect(throws: FormatError.self) { try catalog.ambience(40) }
}

// Every bank must decode, and every sound of the maps in SHR must be where the game's own table puts it.
@Test(.needsDisc)
func catalogDescribesTheSoundsInUse() throws {
    let library = try TestDisc.library(), catalog = try library.soundCatalog()
    for number in SoundCatalog.ambiences {
        #expect(throws: Never.self) { try SoundBank(library.file(atSector: catalog.ambience(number).bank)) }
    }
    for cue in StorySounds.Cue.crashSite + StorySounds.Cue.cafe + StorySounds.Cue.roof {
        let effect = try #require(try catalog.effect(cue.rawValue))
        #expect(effect.program == cue.program && effect.note == cue.note, "\(cue)")
        #expect((effect.bank == .common) == cue.isCommon, "\(cue)")
    }
    for cue in CombatCue.allCases {
        let effect = try #require(try catalog.effect(cue.id))
        #expect(effect.program == cue.program && effect.note == cue.note, "\(cue)")
    }
    #expect(try catalog.effect(SoundCatalog.firstEffect) == nil)
    #expect(throws: FormatError.self) { try catalog.effect(1700) }
}
