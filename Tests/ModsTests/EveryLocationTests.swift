import SH1Assets
import SH1TestSupport
import Testing
@testable import Mods
@testable import SH1Game
@testable import SH1Rendering

/// The new light and fog and the mods are for the whole game. Only what belongs to the town's streets names its maps.
@Test(.needsDisc, .needsMetal, arguments: Location.all)
@MainActor func effectsWorkInEveryLocation(_ location: Location) throws {
    let assets = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(location), combatAssets: assets, isPractice: false)
    let stage = try Stage(mods: EnabledMods.street, rooms: EnabledMods.rooms) { _ in }
    stage.install(world)
    #expect(stage.supportsEnhancedLighting && stage.supportsLayeredFog == stage.hasFog)

    let streets = [OvercastSky().title, StreetLitter().title, StreetWind().title]
    let isTown = ["0_0", "2_0", "2_2", "5_1"].contains("\(location.name.chapter)_\(location.name.section)")
    for title in streets { #expect(stage.modTitles.contains(title) == isTown) }
    #expect(stage.modTitles.contains(SteadyStance().title))
    // The story of the first map gives Harry no weapon.
    for title in [SurfaceImpacts().title, Gunfire().title, Blood().title] {
        #expect(stage.modTitles.contains(title) == (location != .opening))
    }

    if stage.supportsLayeredFog { try stage.setFog(.layered) }
    try stage.setLighting(.enhanced)
    for title in stage.modTitles { try stage.setMod(title, enabled: true) }
    stage.render(
        camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: assets.hero,
        combat: world.combat)
}

/// The original has no fog while the flashlight is on, so the new one is away as well.
@Test func fogFollowsTheLight() {
    #expect(OpeningLight.street.hasFog)
    #expect(!OpeningLight(night: .on).hasFog)
}
