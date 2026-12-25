import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets

// The numbers come from VIN/MAP7_S03.BIN, ANIM/LAST5.DMS and the directory of the disc, read with a separate Python
// script.

/// The checksums of the tables behind the end of the fight, by their offsets in the PAL file.
@Test(.needsDisc) func incubatorFinaleTables() throws {
    let map = try TestDisc.library().file("VIN/MAP7_S03.BIN")
    func sum(_ range: Range<Int>) -> UInt32 { map[range].reduce(0) { $0 &* 31 &+ UInt32($1) } }
    #expect(sum(0x22e88..<0x230a4) == 0x99ea_688b && sum(0x2f08..<0x2f44) == 0xc404_7e45)
    #expect(sum(0x23d5c..<0x23e28) == 0x6985_2907 && sum(0x2154c..<0x2158c) == 0x9346_0456)

    let fires = try TestDisc.combatAssets().fires
    let source = try #require(fires.sources(.incubatorDies, step: 6).first)
    #expect(source.place == [572_211, -32768, -428_441] && source.radii == [8192, 40960])
    #expect(source.ages == .zero && source.sizes == [2048, 4096] && source.density == 40)
    #expect(fires.soundWaits == [4915, 2048])
    #expect([fires.flame, fires.spark].flatMap(\.frames).allSatisfy { $0.sheet == .flames })
    #expect([fires.streak, fires.shred, fires.wisp].flatMap(\.frames).allSatisfy { $0.sheet == .streaks })

    let fall = try TestDisc.combatAssets().monsterIncubator.fallTracks[.falls]
    #expect(fall.keys == 0...74)
}

/// The scene: the places, Harry's keys, the lines and their voices, and the two movies, XA/Z4_01590 and XA/ZC_14392.
@Test(.needsDisc) func incubatorFinale() throws {
    let map = try TestDisc.map(.nowhere, loadStory: false), ending = try #require(map.ending)
    #expect(map.finale == nil && map.finaleKeys != nil)
    #expect([812, 815, 837, 936].allSatisfy(ending.heroKeys.contains))
    #expect([816, 836, 937, 1070, 1111, 1197, 1453].allSatisfy { !ending.heroKeys.contains($0) })
    #expect(ending.speech.count == 9 && map.media?.voices.count == 12)
    #expect(map.media?.frames.count == 158 && ending.lastMovie.frames.count == 1421)
    #expect(map.media?.voices.allSatisfy { !$0.isEmpty } == true && ending.lastMovie.voices.isEmpty)

    let start = 69 * 4096
    let harry = try #require(ending.track.place(of: "HERO", at: start))
    let boss = try #require(ending.track.place(of: "MAR", at: start))
    #expect(simd_distance(harry.position, [139.699, 0, 104.102]) < 0.001 && harry.yaw == 0)
    #expect(simd_distance(boss.position, [139.699, 0, 99.102]) < 0.001 && abs(abs(boss.yaw) - .pi) < 0.001)
    #expect(["LIGHT", "L_INT"].allSatisfy { ending.track.place(of: $0, at: start) != nil })
    // No other arena has one.
    #expect(try TestDisc.map(.roof, loadStory: false).ending == nil)
}

/// The scenes after the fight with the Incubus: the places of LAST4, ENDBA and ENDBB, and Harry's keys.
@Test(.needsDisc) func incubusFinale() throws {
    let map = try TestDisc.map(.nowhere, loadStory: false), ending = try #require(map.incubusEnding)
    let keys = try #require(map.ending).heroKeys
    #expect([1071, 1110, 1198, 1265, 1266, 1374, 1375, 1452].allSatisfy(keys.contains))
    #expect(ending.woman.name == "BAR" && ending.kaufmann.name == "KAU" && ending.baby.name == "BABY")
    #expect([LastMovie.farewell, .ending].allSatisfy { ending.movie($0) == nil })
    // One for the fight and the death, and one for the escape.
    #expect(Set(map.songs.map(\.number)).isSuperset(of: [35, 40]))

    // Native metres and Q12 turns.
    let rows: [(track: SceneTrack, picture: Int, name: String, place: SIMD3<Float>, yaw: Int)] = [
        (ending.deathTrack, 0, "BOS", [139.699, 0, -99.102], 2048),
        (ending.deathTrack, 100, "BOS", [139.699, 0, -99.457], 2048),
        (ending.deathTrack, 200, "HERO", [139.699, 0, -101.602], 0),
        (ending.deathTrack, 315, "HERO", [139.699, 0, -101.102], -170),
        (ending.deathTrack, 314, "BAR", [139.699, 0, -99.852], 2048),
        (ending.deathTrack, 536, "L_INT", [140.562, -2.926, -100.797], 0),
        (ending.deathTrack, 420, "LIGHT", [139.707, -1.988, -98.449], 0),
    ]
    for row in rows {
        let place = try #require(row.track.place(of: row.name, at: row.picture * 4096))
        let native = place.position * [1, -1, -1], turn = place.yaw - Float(row.yaw) / 4096 * 2 * .pi
        #expect(simd_distance(native, row.place) < 0.002, "\(row.name) \(row.picture)")
        #expect(cos(turn) > 0.99999, "\(row.name) \(row.picture)")
    }
}
