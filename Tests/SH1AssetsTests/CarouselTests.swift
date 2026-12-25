import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets

// The numbers come from BG/APU0002.IPD, VIN/MAP6_S04.BIN and ANIM/PARK.DMS, read with a separate Python script.

/// The sector of the merry-go-round places 41 models, and the overlay adds a wheelchair. Four of its triangles have no
/// material. The overlay moves everything else.
@Test(.needsDisc) func carouselMap() throws {
    let map = try TestDisc.map(.carousel, loadStory: false)
    #expect(map.chunks == 1 && map.instances == 41 + 1 && map.triangles == 910 + 502 - 4)
    #expect(map.foliage == nil && map.opening == nil && map.nightmare == nil && map.lamp == nil)
    #expect(Location.carousel.isDark && Location.carousel.isArena && !Location.places.contains(.carousel))
    #expect(map.songs.map(\.number).contains(39))

    let triangles = Dictionary(
        uniqueKeysWithValues: map.props.map { prop in
            (prop.kind, prop.batches.map { ($0.corners.count + $0.overlays.count) / 3 }.reduce(0, +))
        })
    #expect(
        triangles == [
            .outerHorse: 362, .innerHorse: 448, .carouselWall: 148, .carouselStripes: 186, .carouselGate: 42,
            .carouselFence: 52, .carouselColumn: 64,
        ])
    // Only the band around the columns shines by itself.
    #expect(map.effects.isEmpty)
    #expect(map.props.filter { !$0.glows.isEmpty }.map(\.kind) == [.carouselColumn])
    #expect(map.props.flatMap(\.glows).map { $0.corners.count / 3 } == [24])
}

/// The checksum of the tables of Cybil, and where her horses stand.
@Test(.needsDisc) func monsterCybilTables() throws {
    let map = try TestDisc.library().file("VIN/MAP6_S04.BIN")
    #expect(map.u32(0x1f8) == 0x800d_a608)
    #expect(map[0x1ba0..<0x1ea0].reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) } == 0x168a_a38e)

    let assets = try TestDisc.combatAssets().monsterCybil
    #expect(assets.model.jointCount == 18 && !assets.model.translucent && assets.horses.count == 10)
    #expect(assets.horses.count(where: \.isOuter) == 6)
}

/// The scene of her death: the track, Harry's keys and the seven seconds of its last picture. The movie is on the disc
/// as XA/ZC_14392 less seven files.
@Test(.needsDisc) func carouselFinale() throws {
    let map = try TestDisc.map(.carousel, loadStory: false), finale = try #require(map.finale)
    #expect(finale.duration == 7 && finale.heroKeys.contains(1237) && finale.heroKeys.contains(1336))
    #expect(!finale.heroKeys.contains(1236) && map.media?.frames.count == 484)

    let harry = try #require(finale.track.place(of: "HERO", at: 131 * 4096)).position
    let boss = try #require(finale.track.place(of: "MSB", at: 131 * 4096)).position
    #expect(simd_distance(harry, boss) < 2 && finale.track.place(of: "LIGHT", at: 0) != nil)
    #expect(finale.track.place(of: "L_INT", at: 0) != nil)
    // No other arena has one.
    #expect(try TestDisc.map(.roof, loadStory: false).finale == nil)
}
