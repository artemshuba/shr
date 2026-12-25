import SH1TestSupport
import Testing
import simd
@testable import SH1Assets

// The numbers come from BG/SU00FF.IPD and VIN/MAP1_S05.BIN, read with a separate Python script.

/// The arena of the Split Head: one sector without shared models, and the last camera of its map.
@Test(.needsDisc) func boilerRoomMap() throws {
    let map = try TestDisc.map(.boilerRoom, loadStory: false)
    #expect(map.chunks == 1 && map.instances == 5 && map.triangles == 1556)
    #expect(Set(map.batches.map(\.texture)) == ["SUBFB1", "SUBFB2", "SUBFBH"])
    #expect(map.foliage == nil || map.foliage?.sprites.isEmpty == true)
    #expect(map.opening == nil && map.nightmare == nil)
    // The fight has its music without the story.
    #expect(map.songs.map(\.number) == [26])

    let positions = map.batches.flatMap { $0.corners + $0.overlays }.map(\.position)
    let low = positions.reduce(positions[0], simd_min), high = positions.reduce(positions[0], simd_max)
    #expect(simd_distance(low, [9.6992, -4, 9.1016]) < 0.01 && simd_distance(high, [29.6992, 2.8008, 29.1016]) < 0.01)

    // The grating has strips in two layers, as the streets do.
    #expect(sharedGround(of: map.batches) == [])

    try #require(map.cameraZones.count == 71)
    let zone = map.cameraZones[70]
    #expect(zone.trigger.low == [12, 11] && zone.trigger.high == [28, 27])
    #expect(zone.rail.low == [7, 6] && zone.rail.high == [33, 32])
    #expect(zone.lowest == 3.5 && zone.highest == 6 && zone.watchHeight == 1.5625)
}

/// The rings of the pit stay out of the scene, because the game turns them.
@Test(.needsDisc) func boilerRoomParts() throws {
    let map = try TestDisc.map(.boilerRoom, loadStory: false)
    #expect(Set(map.props.map(\.kind)) == [.pitWheel, .pitSphere])
    for prop in map.props { #expect(!prop.batches.isEmpty && !prop.kind.isPlaced) }
}

/// Map_WorldObjectsInit and WORLD_ENV_PRESETS[9].
@Test(.needsDisc) func boilerRoomLamp() throws {
    let lamp = try #require(try TestDisc.map(.boilerRoom, loadStory: false).lamp)
    #expect(lamp.position == [19.7, 3, 19.1] && lamp.direction == [0, -1, 0])
    #expect(lamp.environment.spot == 7372 && lamp.environment.world == 614 && !lamp.environment.isDark)
    #expect(lamp.environment.tint == [4096, 2867, 2457] && !lamp.environment.hasFog)
    #expect(try TestDisc.map(.opening, loadStory: false).lamp == nil)
}

/// TIM/FIRE.TIM starts at line 120 of its page: eight lines with the spark, then the flames.
@Test(.needsDisc) func boilerRoomFireSprites() throws {
    let atlas = try #require(try TestDisc.map(.boilerRoom, loadStory: false).fire).atlas
    let spark = (0..<8).flatMap { y in (0..<8).map { atlas.rgba[(y * atlas.atlasWidth + $0) * 4 + 3] } }
    #expect(spark.contains(255))
    #expect(FireSprites.firstLine + atlas.height == 256)
}

/// Tone 8 of program 0 in MAP105.VAB, `g_Vab_InfoTable[198]`, and the reverb of load task 176.
@Test(.needsDisc) func boilerRoomSound() throws {
    let map = try TestDisc.map(.boilerRoom, loadStory: false)
    #expect(map.sounds != nil)
    #expect(StorySounds.Cue.pit.rawValue == 1478 && StorySounds.Cue.pit.note == 43 && StorySounds.Cue.pit.trim == 0)
    #expect(MapMusic.silence(at: .boilerRoom).reverbDepth == 60)
    #expect(MapMusic.silence(at: .opening).reverbDepth == MapMusic.silentCrashSite.reverbDepth)
}
