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

    let fires = try TestDisc.combatAssets().monsterIncubator.fires, source = fires.source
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
    #expect([816, 836, 937].allSatisfy { !ending.heroKeys.contains($0) })
    #expect(ending.speech.count == 9 && map.media?.voices.count == 10)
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
