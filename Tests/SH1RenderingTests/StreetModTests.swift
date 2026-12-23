import AtomicBase
import Foundation
import Metal
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

/// Paints every surface of the street in one color.
private struct PaintMod: StreetMod {
    var title = "Paint"
    var paints = true

    func surfaceLayer() throws -> SurfaceLayer? {
        guard paints else { return nil }

        return SurfaceLayer(
            function: "test_paint",
            source: """
                inline float3 test_paint(float3 base, ShaderMaterialVertex in,
                                         constant ShaderMaterialParameters& params, texture2d<float> detail,
                                         texture2d<float> map) {
                    constexpr sampler nearest(coord::normalized, filter::nearest);
                    return params.vector12.x == 0 ? base : map.sample(nearest, float2(0.5f)).rgb * params.vector13.x;
                }
                """)
    }

    func addition(to street: StreetScene) throws -> StreetAddition {
        let green = TextureAsset(width: 1, height: 1, bytes: [0, 255, 0, 255])
        return StreetAddition(
            node: Node(name: title), materials: [],
            layer: SurfaceLayer.Content(
                map: .generated(green, colorEncoding: .linear), first: [1, 0, 0, 0], second: [1, 0, 0, 0]))
    }
}

/// Without a mod, the shaders of the street hold nothing for one, and there is nothing to choose.
@Test
@MainActor func aStreetWithoutModsIsUntouched() throws {
    let mods = try StreetMods([])
    #expect(mods.titles.isEmpty && mods.layer == nil && mods.materials.isEmpty)

    for fragment in ["OpeningFog", "LitStreet"] {
        let plain = try OpeningFog.source(header: "", fragment: fragment, layer: mods.layer)
        #expect(!plain.contains("#define STREET_LAYER"))
        let painted = try OpeningFog.source(header: "", fragment: fragment, layer: PaintMod().surfaceLayer())
        #expect(painted.contains("#define STREET_LAYER test_paint"))
    }
}

/// Mods that cannot work together are refused at the start instead of failing quietly.
@Test
@MainActor func conflictingModsAreRefused() throws {
    #expect(try StreetMods([PaintMod(), PaintMod(title: "Objects", paints: false)]).titles == ["Paint", "Objects"])
    #expect(throws: StreetMods.ModError.self) { try StreetMods([PaintMod(), PaintMod(paints: false)]) }
    #expect(throws: StreetMods.ModError.self) { try StreetMods([PaintMod(), PaintMod(title: "Second")]) }
}

/// A layer covers the street under the original and the dynamic lighting and goes away without a trace.
@Test(.needsDisc, .needsMetal)
@MainActor func aSurfaceLayerCoversTheStreet() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let world = World(map: try disc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage(mods: [PaintMod()]) { _ in }
    stage.install(world)
    try stage.setFog(.off)

    func pixels() async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
        let size = CGSize(width: 320, height: 180)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
    func greenShare(_ pixels: [UInt8]) -> Double {
        let green = stride(from: 0, to: pixels.count, by: 4).filter {
            Int(pixels[$0 + 1]) > 100 && Int(pixels[$0 + 1]) > 3 * Int(max(pixels[$0], pixels[$0 + 2]))
        }
        return Double(green.count * 4) / Double(pixels.count)
    }

    for lighting in [LightingMode.original, .dynamic] {
        try stage.setLighting(lighting)
        let plain = try await pixels()
        try stage.setMod("Paint", enabled: true)
        let painted = try await pixels()
        #expect(greenShare(plain) < 0.01 && greenShare(painted) > 0.5, "\(greenShare(painted))")
        try stage.setMod("Paint", enabled: false)
        #expect(try await pixels() == plain)
    }
}

/// A sky of one color with a fog of its own.
private struct SkyMod: StreetMod {
    let title: String
    let density: Float
    let needsEnhancedLighting = true

    func addition(to street: StreetScene) throws -> StreetAddition {
        let descriptor = MTLTextureDescriptor.textureCubeDescriptor(
            pixelFormat: .rgba32Float, size: 1, mipmapped: false)
        let light = try #require(street.device.makeTexture(descriptor: descriptor))
        let fog = RendererFogSettings(isEnabled: false, color: Vector3(1, 0, 0), density: density, startDistance: 1)
        return StreetAddition(
            sky: StreetSky(
                light: light, background: Vector3(1, 0, 0), fog: fog, sunLight: 1, screen: Node(name: title)))
    }
}

/// The sky of a mod replaces the fog of Enhanced and nothing else. With two, the one listed first wins.
@Test(.needsDisc, .needsMetal)
@MainActor func aModSkyBelongsToEnhanced() throws {
    let disc = try TestDisc.library()
    let stage = try Stage(mods: [SkyMod(title: "Thin", density: 0.5), SkyMod(title: "Thick", density: 2)]) { _ in }
    stage.install(World(map: try disc.map(.opening, loadStory: false)))
    var fog: RendererFogSettings { stage.output.scene.renderSettings.fog }
    var screens: [String] { stage.output.camera.children.map(\.name).filter { ["Thin", "Thick"].contains($0) } }
    let original = fog

    try stage.setMod("Thick", enabled: true)
    #expect(fog.density == original.density && screens.isEmpty)
    try stage.setLighting(.enhanced)
    #expect(fog.density == 2 && fog.isEnabled && screens == ["Thick"])
    try stage.setMod("Thin", enabled: true)
    #expect(fog.density == 0.5 && screens == ["Thin"])
    try stage.setFog(.off)
    #expect(!fog.isEnabled)
    try stage.setFog(.original)
    try stage.setMod("Thin", enabled: false)
    #expect(fog.density == 2 && fog.isEnabled && screens == ["Thick"])
    try stage.setLighting(.original)
    #expect(fog.density == original.density && !fog.isEnabled && screens.isEmpty)
}

/// Counts the frames it sees.
private struct FrameMod: StreetMod {
    @MainActor final class Log {
        var frames = [Int?](), built = 0
    }

    let title = "Frames"
    let needsCombat = true
    let log: Log

    func addition(to street: StreetScene) throws -> StreetAddition {
        log.built += 1
        return StreetAddition(update: { [log] in log.frames.append($0.strayShots?.shots.count) })
    }
}

/// An update runs once per frame, only while its option is on, and a location without combat does not offer the option.
@Test(.needsDisc, .needsMetal)
@MainActor func aModFollowsTheCombat() throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let world = World(map: try disc.map(.opening, loadStory: false), combatAssets: resources)
    let log = FrameMod.Log()
    let stage = try Stage(mods: [FrameMod(log: log), PaintMod()]) { _ in }
    func render() {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
    }

    stage.install(world)
    #expect(stage.modTitles == ["Frames", "Paint"])
    render()
    #expect(log.frames.isEmpty && log.built == 0)
    try stage.setMod("Frames", enabled: true)
    for _ in 0..<2 { render() }
    #expect(log.frames == [0, 0])

    // Off, it sees nothing. On again, it starts anew.
    try stage.setMod("Frames", enabled: false)
    render()
    #expect(log.frames.count == 2 && log.built == 1)
    try stage.setMod("Frames", enabled: true)
    render()
    #expect(log.frames.count == 3 && log.built == 2)

    stage.install(World(map: world.map))
    #expect(stage.modTitles == ["Paint"])
    #expect(stage.settings(for: .enhanced)[mod: "Paint"] && !stage.settings(for: .enhanced)[mod: "Frames"])
    #expect(throws: StreetMods.ModError.self) { try stage.setMod("Frames", enabled: true) }
}
