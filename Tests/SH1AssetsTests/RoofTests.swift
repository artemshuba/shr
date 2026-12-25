import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets

// The numbers come from BG/SPUFC02.IPD, BG/SPUFD02.IPD, CHARA/MTH.ILM and VIN/MAP4_S05.BIN, read with a separate Python
// script.

/// The roof over the mall goes over two sectors. Their buffers place 15 and 33 models that exist, and the overlay adds
/// the stairs that have fallen down. Twelve more triangles have no material.
@Test(.needsDisc) func roofMap() throws {
    let map = try TestDisc.map(.roof, loadStory: false)
    #expect(map.chunks == 2 && map.instances == 15 + 33 + 1 && map.triangles == 2876 - 12)
    #expect(Set(map.batches.map(\.texture)) == ["SPRG2F", "SPU06LFF"])
    #expect(map.foliage == nil && map.opening == nil && map.nightmare == nil && map.props.isEmpty)
    // The fight has its music and the sound of its end without the story.
    #expect(map.songs.map(\.number) == [13] && map.sounds?[.omen] != nil)

    #expect(map.lamp == nil && Location.roof.isDark && Location.roof.isArena && !Location.places.contains(.roof))
    let zone = try #require(map.cameraZones.first { $0.id == 6 })
    #expect(zone.trigger.low == [-130, -40] && zone.trigger.high == [-110, 120])
}

/// The checksum of the tables of the moth, and the faces of its wings, which add light to the picture.
@Test(.needsDisc) func floatstingerTables() throws {
    let map = try TestDisc.library().file("VIN/MAP4_S05.BIN")
    #expect(map.u32(0x1d4) == 0x800d_34a8)
    #expect(map[0xe248..<0xe4b0].reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) } == 0xbfb0_3f3d)

    let boss = try TestDisc.combatAssets().floatstinger, model = boss.model
    #expect(model.jointCount == 44 && !model.translucent && boss.blocks.map(\.top) == [6144, -5324, -20480])
    let wings = try #require(model.glow).parts.flatMap(\.corners), body = model.skin.parts.flatMap(\.corners)
    #expect(Set(wings.map(\.joint)).isSuperset(of: 32...43) && Set(body.map(\.joint)).isDisjoint(with: 32...43))
    #expect(wings.count == 264 && wings.count + body.count == 3 * model.triangles)
    // No other enemy has such faces.
    #expect(try TestDisc.combatAssets().hero.glow == nil)
}
