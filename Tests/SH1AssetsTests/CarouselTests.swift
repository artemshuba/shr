import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets

// The numbers come from BG/APU0002.IPD, VIN/MAP6_S04.BIN and ANIM/PARK.DMS, read with a separate Python script.

/// The sector of the merry-go-round places 41 models. Four of its triangles have no material. The overlay moves
/// everything else, and takes the wheelchair away once Harry has saved Cybil.
@Test(.needsDisc) func carouselMap() throws {
    let map = try TestDisc.map(.carousel, loadStory: false)
    #expect(map.chunks == 1 && map.instances == 41 && map.triangles == 910 - 4)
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
            .carouselFence: 52, .carouselColumn: 64, .carouselChair: 502,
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
    // The keys of the other end come with them, and nothing beyond.
    #expect(!finale.heroKeys.contains(1105) && !finale.heroKeys.contains(1453) && map.media?.frames.count == 484)

    let harry = try #require(finale.track.place(of: "HERO", at: 131 * 4096)).position
    let boss = try #require(finale.track.place(of: "MSB", at: 131 * 4096)).position
    #expect(simd_distance(harry, boss) < 2 && finale.track.place(of: "LIGHT", at: 0) != nil)
    #expect(finale.track.place(of: "L_INT", at: 0) != nil)
    // No other arena has one.
    #expect(try TestDisc.map(.roof, loadStory: false).finale == nil)
}

/// The scene of her rescue: its track, everything that it shows, and the words of the two.
@Test(.needsDisc) func carouselRescue() throws {
    let map = try TestDisc.map(.carousel, loadStory: false), finale = try #require(map.finale), rescue = finale.rescue
    for name in ["HERO", "MSB", "ICU", "LIGHT", "L_INT"] {
        #expect(rescue.track.place(of: name, at: 100 * 4096) != nil, "\(name)")
    }
    let harry = try #require(rescue.track.place(of: "HERO", at: 4096)).position
    let boss = try #require(rescue.track.place(of: "MSB", at: 4096)).position
    #expect(simd_distance(harry, boss) < 2.5)
    #expect(rescue.track.shot(at: 100 * 4096).projection == 250 && rescue.track.shot(at: 243 * 4096).projection == 358)

    // The parasite has a motion of its own for its end.
    #expect(rescue.parasite.jointCount == 8 && rescue.parasite.frameCount == 71)
    #expect(rescue.parasiteTracks[.writhe].keys == 0...19 && rescue.parasiteTracks[.dissolve].keys == 20...70)
    #expect(rescue.bottle.name == "BOTL")
    for keys in CarouselRescue.HeroFrames.all {
        #expect(finale.heroKeys.contains(keys.lowerBound) && finale.heroKeys.contains(keys.upperBound), "\(keys)")
    }

    // Harry's first lines time themselves. A press turns the pages of the talk.
    let skippable = rescue.messages.map(\.isSkippable)
    #expect(skippable == Array(repeating: false, count: 5) + Array(repeating: true, count: 17))
    #expect(rescue.messages.first?.text == "Cybil!" && rescue.messages.last?.text == "No matter what.")
    let ends = rescue.messages.indices.filter { rescue.messages[$0].endsGroup }.map { $0 + 18 }
    #expect(ends == [18, 19, 20, 22, 28, 34, 36, 39])
    // One voice for each line, and Cybil's cry.
    #expect(
        map.media?.voices.count == 23
            && CarouselRescue.voice(of: 40) == 0 && CarouselRescue.voice(of: 39) == 22)

    // Its sounds are in the map without its story.
    let sounds = try #require(map.sounds)
    for cue in [StorySounds.Cue.stamp, .bottle, .parasite, .parasiteCry] { #expect(sounds[cue] != nil) }
}
