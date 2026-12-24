import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import Mods
@testable import SH1Game
@testable import SH1Rendering

/// What the mods add grows dark with the alley, also when it is turned on in the dark, and comes back unchanged.
@Test(.needsDisc, .needsMetal, arguments: [OvercastSky() as any StreetMod, StreetLitter()])
@MainActor func modsFollowTheDarkness(_ mod: any StreetMod) async throws {
    let disc = try TestDisc.library()
    let hero = try disc.model("HERO")
    let world = World(map: try TestDisc.map(.opening))
    let stage = try Stage(mods: [mod]) { _ in }
    stage.install(world)
    try stage.setLighting(.enhanced)
    let camera = CameraPose(position: [-263, 2.2, -237], yaw: 0, pitch: -0.3)

    func picture(_ darkness: Float) async throws -> [UInt8] {
        stage.render(camera: camera, fov: world.defaultFOV, player: nil, hero: hero, darkness: darkness)
        let image = await stage.output.renderImage(size: CGSize(width: 320, height: 180))
        return try #require(image).rgba8Pixels
    }
    func mean(_ pixels: [UInt8]) -> Double {
        Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count) - 255.0 / 4
    }

    let plain = try await picture(1)
    try stage.setMod(mod.title, enabled: true)
    let night = try await picture(1)
    let bright = try await picture(0)
    #expect(mean(night) < mean(bright) * 0.6)
    #expect(try await picture(1) == night)

    try stage.setMod(mod.title, enabled: false)
    #expect(try await picture(1) == plain)
    try stage.setMod(mod.title, enabled: true)
    #expect(try await picture(0) == bright)
}

/// The night of Combat Test takes the mods along under every lighting, and turning them off brings its picture back.
@Test(.needsDisc, .needsMetal, arguments: [LightingMode.original, .dynamic, .enhanced])
@MainActor func modsFollowTheNight(_ mode: LightingMode) async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage(mods: EnabledMods.street) { _ in }
    stage.install(world)
    try stage.setLighting(mode)

    func restart(_ time: TimeOfDay) {
        var rules = CombatRules()
        rules.time = time
        world.reset(combatRules: rules)
        for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    }
    func picture() async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        let image = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0)
        return try #require(image).rgba8Pixels
    }
    func mean(_ pixels: [UInt8]) -> Double {
        Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count) - 255.0 / 4
    }
    func setMods(_ enabled: Bool) throws {
        let settings = stage.settings(for: enabled ? .enhanced : .original)
        for name in stage.surfaceNames { stage.setSurfaceLook(settings[surface: name], for: name) }
        for title in stage.modTitles { try stage.setMod(title, enabled: settings[mod: title]) }
    }

    restart(.night)
    // The first frame may round one channel differently.
    _ = try await picture()
    let plain = try await picture()
    try setMods(true)
    let night = try await picture()
    #expect(night != plain)
    try setMods(false)
    #expect(try await picture() == plain)

    try setMods(true)
    #expect(try await picture() == night)
    restart(.day)
    #expect(mean(night) < mean(try await picture()) * 0.6)
}

/// The looks of the asphalt and the darkness share the vectors of one material.
@Test @MainActor func darknessKeepsTheDetailVectors() {
    let image = TextureAsset(width: 1, height: 1, bytes: [0, 0, 0, 255])
    let original = TextureMaterial(diffuse: .generated(image), lightingEnabled: false)
    let material = OpeningFog.material(original, image: image, enabled: true)
    let region = SIMD4<Float>(1, 2, 3, 4)
    material.parameters.vector4 = region
    material.parameters.vector14 = region

    OpeningLight(darkness: 1, lighter: 1).apply(to: material, enhanced: true)
    #expect(material.parameters.vector4 == region && material.parameters.vector14 == region)
}
