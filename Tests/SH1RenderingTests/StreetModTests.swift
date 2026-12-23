import AtomicBase
import Foundation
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

    for fragment in ["OpeningFog", "LitStreet", "Impact"] {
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
