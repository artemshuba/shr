import AtomicBase
import Foundation
import Metal
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
import SHRendering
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
    #expect(mods.ids(in: .town, combat: true).isEmpty && mods.shaders.source.isEmpty && mods.materials.isEmpty)

    for fragment in ["OpeningFog", "LitStreet", "LitSurface"] {
        let plain = try OpeningFog.source(header: "", fragment: fragment, shaders: mods.shaders)
        #expect(!plain.contains("#define STREET_"))
        let shaders = try StreetMods([PaintMod(), LookMod()]).shaders
        let painted = try OpeningFog.source(header: "", fragment: fragment, shaders: shaders)
        #expect(painted.contains("#define STREET_LAYER test_paint"))
        #expect(painted.contains("#define STREET_DETAIL test_look"))
    }
}

/// Mods that cannot work together are refused at the start instead of failing quietly.
@Test
@MainActor func conflictingModsAreRefused() throws {
    let both = try StreetMods([PaintMod(), PaintMod(title: "Objects", paints: false)])
    #expect(both.ids(in: .town, combat: true) == ["Paint", "Objects"])
    #expect(throws: StreetMods.ModError.self) { try StreetMods([PaintMod(), PaintMod(paints: false)]) }
    #expect(throws: StreetMods.ModError.self) { try StreetMods([PaintMod(), PaintMod(title: "Second")]) }
    #expect(throws: StreetMods.ModError.self) { try StreetMods([LookMod(), LookMod(title: "Second")]) }
}

/// A layer covers the street under the original and the dynamic lighting and goes away without a trace.
@Test(.needsDisc, .needsMetal)
@MainActor func aSurfaceLayerCoversTheStreet() async throws {
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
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
    let stage = try Stage(mods: [SkyMod(title: "Thin", density: 0.5), SkyMod(title: "Thick", density: 2)]) { _ in }
    stage.install(World(map: try TestDisc.map(.opening, loadStory: false)))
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
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let log = FrameMod.Log()
    let stage = try Stage(mods: [FrameMod(log: log), PaintMod()]) { _ in }
    func render() {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
    }

    stage.install(world)
    #expect(stage.modIDs == ["Frames", "Paint"])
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
    #expect(stage.modIDs == ["Paint"])
    #expect(stage.settings(for: .enhanced)[mod: "Paint"] && !stage.settings(for: .enhanced)[mod: "Frames"])
    #expect(throws: StreetMods.ModError.self) { try stage.setMod("Frames", enabled: true) }
}

/// Offers the road in green, and in another texture for Enhanced.
private struct LookMod: StreetMod {
    struct Road: StreetSurface {
        let name = "Road", page = "THR0001F", palette = 4, presetLook = "Green"

        func color(at position: SIMD3<Float>) -> Vector3 { Vector3(1, 1, 1) }

        @MainActor func prepare(_ shader: ShaderMaterial, atlas: Atlas, cullMode: MaterialCullMode) -> [SurfaceLook] {
            let blue = TextureAsset(width: 1, height: 1, bytes: [0, 0, 255, 255])
            let material = TextureMaterial(diffuse: .generated(blue), lightingEnabled: false, cullMode: cullMode)
            return [SurfaceLook(name: "Green"), SurfaceLook(name: "Blue", material: material)]
        }

        @MainActor func show(_ look: String?, on shader: ShaderMaterial) {
            shader.parameters.vector4.x = look == "Green" ? 1 : 0
        }
    }

    var title = "Looks"
    var hasSwitch = false

    func surfaceDetail() throws -> SurfaceDetail? {
        SurfaceDetail(
            function: "test_look",
            source: """
                inline float3 test_look(float3 base, ShaderMaterialVertex in, float3 eye,
                                        constant ShaderMaterialParameters& params, texture2d<float> atlas,
                                        texture2d<float> detail, texture2d<float> wear) {
                    return params.vector4.x == 0 ? base : float3(0.0f, 1.0f, 0.0f);
                }
                """)
    }

    func surfaces(of map: MapScene, pictures directory: URL?) -> [any StreetSurface] {
        [Road()]
    }
}

/// Whether two pictures are the same. A shader that also holds the function of a mod can round a few values differently
/// even where that function does nothing.
private func matches(_ first: [UInt8], _ second: [UInt8]) -> Bool {
    let steps = zip(first, second).map { abs(Int($0) - Int($1)) }.filter { $0 > 0 }
    return first.count == second.count && steps.count <= 4 && steps.allSatisfy { $0 == 1 }
}

/// The original texture is always a choice, in every lighting mode, and it is the one of a game without mods.
@Test(.needsDisc, .needsMetal)
@MainActor func aSurfaceKeepsItsOriginalLook() async throws {
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage(mods: [LookMod()]) { _ in }, bare = try Stage { _ in }
    for stage in [stage, bare] { stage.install(world) }
    func pixels(_ stage: Stage) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
        let size = CGSize(width: 320, height: 180)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }

    // A picker without a switch.
    #expect(bare.surfaceNames.isEmpty && stage.surfaceNames == ["Road"] && stage.modIDs.isEmpty)
    #expect(stage.looks(of: "Road") == ["Green", "Blue"])
    #expect(stage.lookNeedsEnhancedLighting("Blue", of: "Road"))
    #expect(!stage.lookNeedsEnhancedLighting("Green", of: "Road"))
    #expect(stage.settings(for: .enhanced)[surface: "Road"] == "Green")
    #expect(stage.settings(for: .original)[surface: "Road"] == nil)

    for lighting in [LightingMode.original, .dynamic, .enhanced] {
        for stage in [stage, bare] { try stage.setLighting(lighting) }
        let original = try await pixels(bare)
        #expect(try await matches(pixels(stage), original))
        stage.setSurfaceLook("Green", for: "Road")
        #expect(try await !matches(pixels(stage), original))
        stage.setSurfaceLook("Blue", for: "Road")
        #expect(try await matches(pixels(stage), original) == (lighting != .enhanced))
        // An unknown look changes nothing.
        stage.setSurfaceLook("Red", for: "Road")
        #expect(try await matches(pixels(stage), original) == (lighting != .enhanced))
        stage.setSurfaceLook(nil, for: "Road")
        #expect(try await matches(pixels(stage), original))
    }

    // An arena has a shader of its own.
    stage.install(World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources))
    #expect(stage.surfaceNames.isEmpty)
}

/// Enhanced gives the looks that a mod draws the light of the textures of the disc around them. One that changes nothing
/// cannot be told from the original, by day and in the flashlight.
@Test(.needsDisc, .needsMetal, arguments: [TimeOfDay.day, .night])
@MainActor func aPaintedLookGetsTheLightOfTheStreet(at time: TimeOfDay) async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage(mods: [LookMod()]) { _ in }
    stage.install(world)
    try stage.setLighting(.enhanced)
    var rules = CombatRules()
    rules.time = time
    world.reset(combatRules: rules)
    for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }

    func pixels() async throws -> [Int] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        let size = CGSize(width: 320, height: 180)
        let image = await stage.output.renderImage(size: size, shaderTime: 0)
        return try #require(image).rgba8Pixels.map(Int.init)
    }
    func nodes(under node: Node) -> [Node] { [node] + node.children.flatMap(nodes) }
    func materials() -> [ShaderMaterial] {
        nodes(under: stage.output.scene.root).filter { $0.name != "Shader warm-up" }
            .compactMap { $0.getComponent(MeshComponent.self)?.material as? ShaderMaterial }
            .filter { $0.shaderID == LitSurface.id }
    }

    _ = try await pixels()
    let disc = try await pixels()
    #expect(materials().isEmpty)
    // A live frame would show the looks in white until their shaders are ready.
    let warmed = nodes(under: stage.output.scene.root).filter { $0.name == "Shader warm-up" }
        .compactMap { ($0.getComponent(MeshComponent.self)?.material as? ShaderMaterial)?.shaderID }
    #expect(Set([LitSurface.id, LitSurface.lampID]).isSubset(of: warmed))

    stage.setSurfaceLook("Green", for: "Road")
    let painted = materials()
    #expect(!painted.isEmpty && painted.allSatisfy { $0.baked == nil })
    #expect(try await pixels() != disc)

    // The function of the mod then returns the color of the disc.
    // The engine smooths its own textures in linear light, which changes a few edges.
    for material in painted { material.parameters.vector4.x = 0 }
    let steps = zip(try await pixels(), disc).map { abs($0 - $1) }
    #expect(steps.allSatisfy { $0 <= 24 })
    #expect(Double(steps.reduce(0, +)) / Double(steps.count) < 0.1)
}

/// A surface can belong to a switch. A remembered look stays dormant while it is off.
@Test(.needsDisc, .needsMetal)
@MainActor func groupedLooksRespectTheSwitch() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let stage = try Stage(mods: [LookMod(hasSwitch: true)]) { _ in }
    stage.install(World(map: map))
    #expect(stage.mod(ofSurface: "Road") == "Looks")
    var choices = GraphicsChoices(.original)
    #expect(stage.settings(for: choices)[surface: "Road"] == nil)
    choices[mod: "Looks"] = true
    #expect(stage.settings(for: choices)[surface: "Road"] == "Green")
    choices[surface: "Road"] = "Blue"
    choices[mod: "Looks"] = false
    #expect(stage.settings(for: choices)[surface: "Road"] == nil)
    choices[mod: "Looks"] = true
    #expect(stage.settings(for: choices)[surface: "Road"] == "Blue")
    choices[surface: "Road"] = ""
    #expect(stage.settings(for: choices)[surface: "Road"] == nil)
}

private struct CrownPaint: StreetMod {
    let title = "Crown paint"

    func addition(to street: StreetScene) throws -> StreetAddition {
        StreetAddition(foliageTexture: TextureAsset(width: 1, height: 1, bytes: [255, 0, 0, 255]))
    }
}

@Test(.needsDisc, .needsMetal)
@MainActor func crownsRestoreTheirAtlasAcrossLightingModes() async throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let tree = try #require(map.foliage?.sprites.first)
    let camera = CameraPose(position: tree.foot + [0, tree.halfHeight, 3], yaw: 0, pitch: 0)
    let assets = try TestDisc.combatAssets()
    let stage = try Stage(mods: [CrownPaint()]) { _ in }
    stage.install(World(map: map, combatAssets: assets))
    func pixels() async throws -> [UInt8] {
        stage.render(camera: camera, fov: 1, player: nil, hero: assets.hero)
        let size = CGSize(width: 320, height: 180)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
    for mode in [LightingMode.original, .enhanced] {
        try stage.setLighting(mode)
        _ = try await pixels()
        let plain = try await pixels()
        try stage.setMod(CrownPaint().id, enabled: true)
        let painted = try await pixels()
        let changed = painted != plain
        #expect(changed)
        try stage.setMod(CrownPaint().id, enabled: false)
        let restored = try await pixels() == plain
        #expect(restored)
    }
}

private struct RoomPaint: RoomMod {
    static let id = "Floor paint"

    let switches = [ModSwitch(id: id, title: "Floor paint")]

    func detail(of location: Location, pictures directory: URL?) -> RoomDetail? {
        let green = TextureAsset(width: 1, height: 1, bytes: [0, 255, 0, 255])
        let floor = RoomDetail.Surface(
            TexturePalette("THRCF1", 0), layer: DeferredTexture { .generated(green, colorEncoding: .linear) },
            mode: .replaceColor
        ) { _, _ in .zero }
        return RoomDetail(mod: Self.id, strength: 1, surfaces: [floor])
    }
}

/// A replacement can brighten even dark texels. Turning it off restores the unmodified room.
@Test(.needsDisc, .needsMetal)
@MainActor func roomColorRestoresTheDisc() async throws {
    let assets = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.cafe, loadStory: false), combatAssets: assets)
    let stage = try Stage(rooms: [RoomPaint()]) { _ in }
    let bare = try Stage { _ in }
    for scene in [stage, bare] { scene.install(world) }

    func pixels(_ scene: Stage) async throws -> [UInt8] {
        let camera = CameraPose(position: [3.8, 1, -270], yaw: 0, pitch: 1.5)
        scene.render(camera: camera, fov: 1, player: nil, hero: assets.hero, isFreeCamera: true)
        let size = CGSize(width: 160, height: 100)
        return try #require(await scene.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }

    let original = try await pixels(bare)
    #expect(stage.modIDs == [RoomPaint.id])
    #expect(try await matches(pixels(stage), original))
    try stage.setMod(RoomPaint.id, enabled: true)
    let painted = try await pixels(stage)
    let center = 4 * (50 * 160 + 80)
    #expect(painted[center + 1] > 200 && painted[center] < 30 && painted[center + 2] < 30)
    try stage.setMod(RoomPaint.id, enabled: false)
    #expect(try await matches(pixels(stage), original))
    try stage.setMod(RoomPaint.id, enabled: true)
    #expect(try await matches(pixels(stage), painted))
}
