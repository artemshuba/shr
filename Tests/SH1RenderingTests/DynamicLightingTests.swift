import AtomicBase
import CoreImage
import Foundation
import Metal
import SH1Assets
import SH1Game
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Rendering

/// The optional lighting against the original picture of the same frame.
@Test(.needsDisc, .needsMetal)
@MainActor func dynamicLightingShadesTheStreet() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let map = try disc.map(.opening, loadStory: false)
    let street = LitScene(
        stage: try Stage { _ in }, world: World(map: map, combatAssets: resources), hero: resources.hero)
    try #require(street.stage.supportsDynamicLighting)

    // The two shaders round a few pixels differently.
    let rounding = 0.01

    // Standing: the shadow darkens some of the picture, and nothing lights up the open road.
    let original = try await street.picture(.original)
    let shaded = try await street.picture(.dynamic)
    #expect(abs(shaded.road - original.road) < rounding)
    #expect(shaded.darkerPixels(than: original) > 100)
    #expect(try await street.picture(.original).pixels == original.pixels)

    // Hard edges leave fewer half-dark pixels between the light and the shadow. Soft ones come back unchanged.
    street.stage.setShadows(.hard)
    let hard = try await street.picture(.dynamic)
    #expect(abs(hard.road - original.road) < rounding)
    #expect(hard.darkerPixels(than: original) > 100)
    #expect(hard.shadowEdge(from: original) < shaded.shadowEdge(from: original) * 0.8)
    street.stage.setShadows(.soft)
    #expect(try await street.picture(.dynamic).pixels == shaded.pixels)

    // Firing: the flash reaches the road, only with dynamic lighting and only while it is drawn.
    try street.fire()
    let before = try await street.picture(.original)
    let lit = try await street.picture(.dynamic)
    #expect(before.road == original.road)
    #expect(lit.road > before.road + 2)
    street.settle()
    #expect(try await abs(street.picture(.dynamic).road - original.road) < rounding)

    // A new location starts over, and without the combat test there is nothing to switch.
    street.stage.install(World(map: map))
    #expect(!street.stage.supportsDynamicLighting)
    #expect(throws: LitStreet.LightingError.self) { try street.stage.setLighting(.dynamic) }
}

/// Synthetic scans make the switch test independent of the local artwork.
private func materialFixture() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
}

private func writeSheet(_ file: URL, width: Int) throws {
    let image = CIImage(color: CIColor(red: 0.8, green: 0.8, blue: 0.8))
        .cropped(to: CGRect(x: 0, y: 0, width: width, height: 64))
    try CIContext().writePNGRepresentation(
        of: image, to: file, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
}

@Test func asphaltRequiresTwoSquareScans() throws {
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "Asphalt.png")
    try writeSheet(file, width: 64)
    #expect(StreetMaterials(directory: directory)["THR0001F", 4] == nil)
    try writeSheet(file, width: 128)
    let materials = StreetMaterials(directory: directory)
    #expect(materials["THR0001F", 4]?.surface.hasWear == true)
    #expect(materials["THR0001F", 0] == nil)
}

/// The road keeps its paint and covers without the colored dither. The other palettes do not change.
@Test(.needsDisc)
func roadTintDropsTheDither() throws {
    let map = try TestDisc.library().map(.opening, loadStory: false)
    let atlas = try #require(map.batches.first { $0.texture == "THR0001F" }).atlas
    let palette = 4
    let calm = StreetTint.calm(
        atlas, palette: palette, highlights: [0.20, 0.48], discs: [[208, 16, 13, 16], [208, 48, 13, 16]])
    let origin = SIMD2(palette % atlas.columns * atlas.width, palette / atlas.columns * atlas.height)

    func texels(_ bytes: [UInt8], _ columns: Range<Int>, _ rows: Range<Int>) -> [SIMD3<Float>] {
        rows.flatMap { y in
            columns.map { x in
                let i = ((origin.y + y) * atlas.atlasWidth + origin.x + x) * 4
                return SIMD3(Float(bytes[i]), Float(bytes[i + 1]), Float(bytes[i + 2]))
            }
        }
    }
    func spread(_ texels: [SIMD3<Float>]) -> Float {
        let green = texels.map(\.y)
        return (green.max() ?? 0) - (green.min() ?? 0)
    }

    // The plain tile and a manhole cover.
    let before = texels(atlas.rgba, 160..<192, 32..<64), after = texels(calm.bytes, 160..<192, 32..<64)
    #expect(spread(after) < spread(before) / 2)
    #expect(after.allSatisfy { abs($0.x - $0.y) <= 1 && abs($0.z - $0.y) <= 4 })
    #expect(spread(texels(calm.bytes, 197..<219, 5..<27)) > spread(after) * 2)

    // The white line stands out as before.
    let line = texels(calm.bytes, 226..<230, 40..<60)
    #expect((line.map(\.y).min() ?? 0) > (after.map(\.y).max() ?? 255) * 2)

    let untouched = (0..<atlas.atlasWidth * atlas.atlasHeight).allSatisfy { i in
        let x = i % atlas.atlasWidth - origin.x, y = i / atlas.atlasWidth - origin.y
        let inside = (0..<atlas.width).contains(x) && (0..<atlas.height).contains(y)
        return calm.bytes[i * 4 + 3] == atlas.rgba[i * 4 + 3]
            && (inside || calm.bytes[i * 4..<i * 4 + 3].elementsEqual(atlas.rgba[i * 4..<i * 4 + 3]))
    }
    #expect(untouched)
}

@Test(.needsDisc, .needsMetal)
@MainActor func streetMaterialsShareOnePage() async throws {
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    try writeSheet(directory.appending(path: "Asphalt.png"), width: 128)
    try writeSheet(directory.appending(path: "stone.png"), width: 64)
    let table = """
        [
            {"page":"THR0001F", "palette":4, "material":"Asphalt"},
            {"page":"THR0001F", "palette":0, "material":"Stone"},
            {"page":"THR0001F", "palette":1, "material":"Missing"}
        ]
        """
    let stone = """
        {"sheet":"stone.png", "projection":"xz", "detailMeters":2, "midpoint":112, "strength":1}
        """
    try table.write(to: directory.appending(path: "Opening.json"), atomically: true, encoding: .utf8)
    try stone.write(to: directory.appending(path: "Stone.json"), atomically: true, encoding: .utf8)

    let disc = try TestDisc.library()
    let map = try disc.map(.opening, loadStory: false)
    let page = try #require(map.batches.first { $0.texture == "THR0001F" })
    let groups = StreetMaterials(directory: directory).groups(page.corners, batch: page)
    // PAL packets from the eleven street sectors and the alley. The other four palettes share one draw.
    #expect(groups.count == 3)
    #expect(groups.first { $0.0?.name == "Stone" }?.1.count == 2614 * 3)
    let asphalt = try #require(groups.first { $0.0?.name == "Asphalt" }).1
    let alley = asphalt.filter { $0.position.x < -80 && $0.position.z < -200 }
    #expect(asphalt.count - alley.count == 11198 * 3 && alley.count == 502 * 3)
    #expect(groups.reduce(0) { $0 + $1.1.count } == page.corners.count)

    let assets = try CombatAssets(disc)
    let world = World(map: map, combatAssets: assets)
    let stage = try Stage { _ in }
    let street = LitScene(stage: stage, world: world, hero: assets.hero)
    stage.install(world, materialDirectory: directory)
    #expect(stage.surfaceNames == ["Asphalt", "Stone"])
    #expect(!stage.hasWear("Stone"))
    let baseline = try await street.picture(.original)
    stage.setSurfaceMode(.upscaled, for: "Stone")
    let detail = try await street.picture(.original)
    #expect(!detail.pixels.elementsEqual(baseline.pixels))
    #expect(detail.road == baseline.road)
    stage.setSurfaceMode(.layered, for: "Asphalt")
    #expect(try await street.picture(.original).road > detail.road + 3)
    stage.setSurfaceMode(.original, for: "Asphalt")
    #expect(try await street.picture(.original).pixels.elementsEqual(detail.pixels))
}

@Test(.needsDisc, .needsMetal)
@MainActor func asphaltSwitchesWithStreetLighting() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let map = try disc.map(.opening, loadStory: false)
    let world = World(map: map, combatAssets: resources)
    let stage = try Stage { _ in }
    let street = LitScene(stage: stage, world: world, hero: resources.hero)
    #expect(stage.surfaceNames.isEmpty)
    let plain = try await street.picture(.original)
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    try writeSheet(directory.appending(path: "Asphalt.png"), width: 128)
    stage.install(world, materialDirectory: directory)
    try #require(stage.hasWear("Asphalt"))
    #expect(try await street.picture(.original).pixels == plain.pixels)

    for lighting in [LightingMode.original, .dynamic] {
        let baseline = try await street.picture(lighting)
        stage.setSurfaceMode(.upscaled, for: "Asphalt")
        let fine = try await street.picture(lighting)
        #expect(fine.road > baseline.road + 3)
        stage.setSurfaceMode(.layered, for: "Asphalt")
        let worn = try await street.picture(lighting)
        #expect(abs(worn.road - fine.road) > 1)
        // The sky and façades stay identical. Fog can change independently.
        let top = Picture.width * 4 * (Picture.height / 3)
        #expect(worn.pixels.prefix(top).elementsEqual(baseline.pixels.prefix(top)))
        try stage.setFog(.layered)
        let haze = try await street.picture(lighting)
        #expect(!haze.pixels.elementsEqual(worn.pixels))
        try stage.setFog(.off)
        #expect(try await street.picture(lighting).road != worn.road)
        try stage.setFog(.original)
        #expect(try await street.picture(lighting).pixels == worn.pixels)
        stage.setSurfaceMode(.original, for: "Asphalt")
        #expect(try await street.picture(lighting).pixels == baseline.pixels)
    }
    stage.setSurfaceMode(.layered, for: "Asphalt")
    stage.install(world)
    #expect(stage.surfaceNames.isEmpty)
    #expect(try await street.picture(.original).pixels == plain.pixels)
}

/// Switching pipelines must restore both the selected artwork and the fog implementation.
@Test(.needsDisc, .needsMetal)
@MainActor func enhancedStreetRestoresPALAndDynamicLighting() async throws {
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    try writeSheet(directory.appending(path: "Asphalt.png"), width: 128)
    for channel in ["Color", "Normal", "Height", "ORM"] {
        try writeSheet(directory.appending(path: "Asphalt-\(channel).png"), width: 64)
    }
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let map = try disc.map(.opening, loadStory: false)
    let world = World(map: map, combatAssets: resources)
    let stage = try Stage { _ in }
    let street = LitScene(stage: stage, world: world, hero: resources.hero)
    stage.install(world, materialDirectory: directory)
    stage.setSurfaceMode(.upscaled, for: "Asphalt")
    let original = try await street.picture(.original)
    let dynamic = try await street.picture(.dynamic)
    // With a detail mode, the road looks as it does in Dynamic. Without one, it uses the baked maps.
    let painted = try await street.picture(.enhanced)
    stage.setSurfaceMode(.original, for: "Asphalt")
    let enhanced = try await street.picture(.enhanced)
    #expect(abs(painted.road - dynamic.road) < abs(enhanced.road - dynamic.road))
    #expect(stage.output.scene.renderSettings.fog.isEnabled)
    #expect(stage.output.scene.renderSettings.shadow.isEnabled)
    #expect(abs(enhanced.road - dynamic.road) > 1)
    try stage.setFog(.off)
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)
    let clear = try await street.picture(.enhanced)
    #expect(!clear.pixels.elementsEqual(enhanced.pixels))
    _ = try await street.picture(.original)
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)
    #expect(try await street.picture(.enhanced).pixels.elementsEqual(clear.pixels))
    try stage.setFog(.layered)
    let drifting = try await street.picture(.enhanced)
    #expect(!drifting.pixels.elementsEqual(enhanced.pixels))
    try stage.setFog(.original)
    stage.setSurfaceMode(.upscaled, for: "Asphalt")
    #expect(try await street.picture(.enhanced).pixels.elementsEqual(painted.pixels))
    #expect(try await street.picture(.dynamic).pixels.elementsEqual(dynamic.pixels))
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)
    #expect(try await street.picture(.original).pixels.elementsEqual(original.pixels))
    #expect(!stage.output.scene.renderSettings.shadow.isEnabled)

    stage.setSurfaceMode(.original, for: "Asphalt")
    _ = try await street.picture(.enhanced)
    try street.fire()
    #expect(try await street.picture(.enhanced).road > enhanced.road)
    stage.install(World(map: map))
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)
    #expect(!stage.output.scene.renderSettings.shadow.isEnabled)
    #expect(!stage.supportsDynamicLighting)
    try stage.setLighting(.enhanced)
    #expect(stage.output.scene.renderSettings.fog.isEnabled)
    try stage.setLighting(.original)
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)
}

/// The overcast sky is a live-frame effect of Enhanced and leaves no trace once it is off.
@Test(.needsDisc, .needsMetal)
@MainActor func overcastSkyBrightensAboveTheFog() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let map = try disc.map(.opening, loadStory: false)
    let stage = try Stage { _ in }
    let street = LitScene(stage: stage, world: World(map: map, combatAssets: resources), hero: resources.hero)

    // Enhanced alone has the same fog everywhere. The sky rises above it, brighter toward the top.
    let original = try await street.livePicture(.original)
    let flat = try await street.livePicture(.enhanced)
    try stage.setOvercastSky(true)
    let overcast = try await street.livePicture(.enhanced)
    #expect(overcast.top > flat.top + 60)

    // The fog switch hides the sky and brings it back.
    try stage.setFog(.off)
    #expect(try await street.livePicture(.enhanced).top < overcast.top - 60)
    try stage.setFog(.original)
    #expect(try await street.livePicture(.enhanced).pixels == overcast.pixels)

    // The other modes ignore it, and Enhanced returns to its flat fog.
    #expect(try await street.livePicture(.original).pixels == original.pixels)
    #expect(try await street.livePicture(.enhanced).pixels == overcast.pixels)
    try stage.setOvercastSky(false)
    #expect(try await street.livePicture(.enhanced).pixels == flat.pixels)

    // A new location starts over.
    try stage.setOvercastSky(true)
    stage.install(World(map: map))
    #expect(try await street.livePicture(.enhanced).top < overcast.top - 60)
}

private struct Picture {
    static let width = 560, height = 315
    static let size = CGSize(width: width, height: height)
    /// Open road right of Harry, clear of his shadow and the lamp's.
    private static let roadColumns = 420..<540, roadRows = 250..<310

    let pixels: [UInt8]

    /// The mean 8-bit value of the open road.
    var road: Double {
        var sum = 0
        for y in Self.roadRows {
            for x in Self.roadColumns { sum += brightness(y * Self.width + x) }
        }
        return Double(sum) / Double(3 * Self.roadRows.count * Self.roadColumns.count)
    }

    /// The mean 8-bit value of the topmost rows, where the fog hides the town.
    var top: Double {
        let rows = 8
        let sum = (0..<rows * Self.width).reduce(0) { $0 + brightness($1) }
        return Double(sum) / Double(3 * rows * Self.width)
    }

    func darkerPixels(than other: Picture) -> Int {
        /// Summed over the three channels, clear of rounding.
        let visibleStep = 24
        return (0..<Self.width * Self.height).filter { brightness($0) < other.brightness($0) - visibleStep }.count
    }

    /// The share of the pixels shaded at all that are only slightly darker than in `other`, around Harry's feet.
    func shadowEdge(from other: Picture) -> Double {
        /// The ground between Harry and the open road.
        let columns = 300..<370, rows = 230..<260
        var slight = 0, shaded = 0
        for y in rows {
            for x in columns {
                let before = Double(other.brightness(y * Self.width + x))
                let loss = 1 - Double(brightness(y * Self.width + x)) / max(1, before)
                if loss > 0.03 { shaded += 1 }
                if loss > 0.03 && loss < 0.25 { slight += 1 }
            }
        }
        return Double(slight) / Double(max(1, shaded))
    }

    private func brightness(_ pixel: Int) -> Int { pixels[pixel * 4..<pixel * 4 + 3].reduce(0) { $0 + Int($1) } }
}

/// The combat test's street with Harry in view from the side.
@MainActor private final class LitScene {
    let stage: Stage
    private var world: World
    private let hero: CharacterModel
    private let camera: CameraPose

    init(stage: Stage, world: World, hero: CharacterModel) {
        self.stage = stage
        self.world = world
        self.hero = hero
        var camera = world.camera
        if let player = world.visiblePlayer {
            camera.position = player.position + [2.6, 1.7, 1.6]
            camera.yaw = -.pi * 0.32
            camera.pitch = 0.22
        }
        self.camera = camera
        stage.install(world)
    }

    func fire() throws {
        world.combatKey(.attack, down: true)
        for _ in 0..<240 where world.combat?.effects.flash == nil { tick() }
        world.combatKey(.attack, down: false)
        let flash = try #require(world.combat?.effects.flash)
        #expect(flash.brightness > 0 && flash.brightness <= 1)
        #expect(simd_distance(flash.center, flash.muzzle) < 0.3)
    }

    /// Lets the flash end.
    func settle() {
        for _ in 0..<12 { tick() }
    }

    func picture(_ mode: LightingMode) async throws -> Picture {
        try draw(mode)
        let image = try #require(await stage.output.renderImage(size: Picture.size, shaderTime: 0))
        return Picture(pixels: image.rgba8Pixels)
    }

    /// A frame as the window shows it. Unlike a still, it has a scene depth to read.
    func livePicture(_ mode: LightingMode) async throws -> Picture {
        try draw(mode)
        let renderer = try #require(stage.output.runtime.renderer as? MetalRenderer)
        renderer.applySceneRenderSettings(stage.output.scene.renderSettings)
        let image = try #require(
            await renderer.renderAccumulatedImage(
                scene: stage.output.scene, camera: stage.output.camera, size: Picture.size, frames: 1))
        return Picture(pixels: image.rgba8Pixels)
    }

    private func draw(_ mode: LightingMode) throws {
        try stage.setLighting(mode)
        stage.render(
            camera: camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: hero, combat: world.combat)
    }

    private func tick() { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
}
