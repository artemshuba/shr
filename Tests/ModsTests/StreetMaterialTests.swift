import AtomicBase
import CoreImage
import Foundation
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import Mods
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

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

/// A sheet with only the detail does not fit the asphalt, whose table asks for wear too.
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

@Test func streetRepaintRequiresAlignedCellsAndUniformScale() throws {
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "Paint.png")
    try writeSheet(file, width: 128)
    #expect(StreetMaterials.Repaint(region: [192, 0, 64, 32], file: file) != nil)
    #expect(StreetMaterials.Repaint(region: [1, 0, 64, 32], file: file) == nil)
    #expect(StreetMaterials.Repaint(region: [224, 0, 64, 32], file: file) == nil)
    #expect(StreetMaterials.Repaint(region: [128, 0, 64, 64], file: file) == nil)
    #expect(StreetMaterials.Repaint(region: [128, 0, 0, 32], file: file) == nil)
}

/// A page of 64 by 32 texels. The left cell is dark. The right one is lighter and has a white line down its middle.
private func tonePage() throws -> Atlas {
    var tim = Data()
    func append(_ value: Int, bytes: Int) { for byte in 0..<bytes { tim.append(UInt8(value >> (byte * 8) & 255)) } }
    for word in [16, 8, 12 + 32] { append(word, bytes: 4) }
    for half in [0, 0, 16, 1] { append(half, bytes: 2) }
    // Grays of 32, 49 and 230 of 255.
    for index in 0..<16 { append([0, 4, 6, 28].dropFirst(index).first.map { $0 * 0b10000100001 } ?? 0, bytes: 2) }
    append(12 + 64 * 32 / 2, bytes: 4)
    for half in [0, 0, 64 / 4, 32] { append(half, bytes: 2) }
    for _ in 0..<32 {
        for x in stride(from: 0, to: 64, by: 2) {
            append(x < 32 ? 0x11 : (44..<52).contains(x) ? 0x33 : 0x22, bytes: 1)
        }
    }
    return try Atlas(tim)
}

/// A repaint gets the tone of each cell up to its edge, so that the cells fit as on the disc, and keeps its grain.
@Test func repaintTakesTheToneOfThePage() throws {
    let scale = 4, width = 64 * scale, height = 32 * scale
    var sheet = [UInt8]()
    for y in 0..<height {
        for x in 0..<width {
            let gray = ((44 * scale)..<(52 * scale)).contains(x) ? 200 : 42
            let value = UInt8(gray + ((x + y).isMultiple(of: 2) ? 3 : -3))
            sheet += [value, value, value, 255]
        }
    }
    let matched = RepaintTone.match(
        sheet, scale: scale, to: try tonePage(), palette: 0, region: [0, 0, 64, 32], highlights: [0.2, 0.48])

    // The edges of the cells and the ground beside the line are the places where a tone could leak.
    for (texel, tone) in [(0, 32), (31, 32), (32, 49), (43, 49), (44, 230), (51, 230), (52, 49), (63, 49)] {
        let values = (0..<scale).flatMap { y in
            (0..<scale).map { x in Int(matched[(y * width + texel * scale + x) * 4]) }
        }
        #expect(abs(values.reduce(0, +) / values.count - tone) <= 1)
        #expect((values.max() ?? 0) - (values.min() ?? 0) == 6)
    }
    #expect(stride(from: 3, to: matched.count, by: 4).allSatisfy { matched[$0] == 255 })
}

@Test(.needsDisc, .needsMetal)
@MainActor func streetRepaintOnlyChangesUpscaled() async throws {
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    try writeSheet(directory.appending(path: "Asphalt.png"), width: 128)
    let assets = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: assets)
    let stage = try Stage(mods: [HDTextures()], pictures: PictureFolders(streets: directory)) { _ in }
    let street = RoadScene(stage: stage, world: world, hero: assets.hero)
    stage.install(world)
    let original = try await street.picture(.original)
    stage.setSurfaceLook("Upscaled", for: "Asphalt")
    let detail = try await street.picture(.original)
    stage.setSurfaceLook("Layered", for: "Asphalt")
    let wear = try await street.picture(.original)

    let file = directory.appending(path: "Asphalt-Upscaled.png")
    let sheet = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 256, height: 256))
    try CIContext().writePNGRepresentation(
        of: sheet, to: file, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    stage.install(world)
    stage.setSurfaceLook("Upscaled", for: "Asphalt")
    let restored = try await street.picture(.original)
    #expect(restored.road > detail.road + 10)
    stage.setSurfaceLook("Layered", for: "Asphalt")
    #expect(try await street.picture(.original).pixels == wear.pixels)
    stage.setSurfaceLook("Upscaled", for: "Asphalt")
    #expect(try await street.picture(.original).pixels == restored.pixels)
    stage.setSurfaceLook(nil, for: "Asphalt")
    #expect(try await street.picture(.original).pixels == original.pixels)
}

/// The road keeps its paint and covers without the colored dither. The other palettes do not change.
@Test(.needsDisc)
func roadTintDropsTheDither() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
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
    let source = atlas.unpacked()
    let before = texels(source, 160..<192, 32..<64), after = texels(calm.bytes, 160..<192, 32..<64)
    #expect(spread(after) < spread(before) / 2)
    #expect(after.allSatisfy { abs($0.x - $0.y) <= 1 && abs($0.z - $0.y) <= 4 })
    #expect(spread(texels(calm.bytes, 197..<219, 5..<27)) > spread(after) * 2)

    // The white line stands out as before.
    let line = texels(calm.bytes, 226..<230, 40..<60)
    #expect((line.map(\.y).min() ?? 0) > (after.map(\.y).max() ?? 255) * 2)

    let untouched = (0..<atlas.atlasWidth * atlas.atlasHeight).allSatisfy { i in
        let x = i % atlas.atlasWidth - origin.x, y = i / atlas.atlasWidth - origin.y
        let inside = (0..<atlas.width).contains(x) && (0..<atlas.height).contains(y)
        return calm.bytes[i * 4 + 3] == source[i * 4 + 3]
            && (inside || calm.bytes[i * 4..<i * 4 + 3].elementsEqual(source[i * 4..<i * 4 + 3]))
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

    let map = try TestDisc.map(.opening, loadStory: false)
    let page = try #require(map.batches.first { $0.texture == "THR0001F" })
    let groups = StreetSurfaces(StreetMaterials(directory: directory).surfaces).groups(page.corners, batch: page)
    // PAL packets from the eleven street sectors and the alley. The other four palettes share one draw.
    #expect(groups.count == 3)
    #expect(groups.first { $0.0?.name == "Stone" }?.1.count == 2614 * 3)
    let asphalt = try #require(groups.first { $0.0?.name == "Asphalt" }).1
    let alley = asphalt.filter { $0.position.x < -80 && $0.position.z < -200 }
    #expect(asphalt.count - alley.count == 11198 * 3 && alley.count == 502 * 3)
    #expect(groups.reduce(0) { $0 + $1.1.count } == page.corners.count)

    let assets = try TestDisc.combatAssets()
    let world = World(map: map, combatAssets: assets)
    let stage = try Stage(mods: [HDTextures()], pictures: PictureFolders(streets: directory)) { _ in }
    let street = RoadScene(stage: stage, world: world, hero: assets.hero)
    stage.install(world)
    #expect(stage.surfaceNames == ["Asphalt", "Stone"])
    #expect(stage.looks(of: "Asphalt") == ["Upscaled", "Layered"] && stage.looks(of: "Stone") == ["Upscaled"])
    let baseline = try await street.picture(.original)
    stage.setSurfaceLook("Upscaled", for: "Stone")
    let detail = try await street.picture(.original)
    #expect(!detail.pixels.elementsEqual(baseline.pixels))
    #expect(detail.road == baseline.road)
    stage.setSurfaceLook("Layered", for: "Asphalt")
    #expect(try await street.picture(.original).road > detail.road + 3)
    stage.setSurfaceLook(nil, for: "Asphalt")
    #expect(try await street.picture(.original).pixels.elementsEqual(detail.pixels))
}

@Test(.needsDisc, .needsMetal)
@MainActor func asphaltSwitchesWithStreetLighting() async throws {
    let directory = try materialFixture()
    defer { try? FileManager.default.removeItem(at: directory) }
    let resources = try TestDisc.combatAssets()
    let map = try TestDisc.map(.opening, loadStory: false)
    let world = World(map: map, combatAssets: resources)
    let stage = try Stage(mods: [HDTextures()], pictures: PictureFolders(streets: directory)) { _ in }
    let street = RoadScene(stage: stage, world: world, hero: resources.hero)
    #expect(stage.surfaceNames.isEmpty)
    let plain = try await street.picture(.original)
    try writeSheet(directory.appending(path: "Asphalt.png"), width: 128)
    stage.install(world)
    try #require(stage.looks(of: "Asphalt") == ["Upscaled", "Layered"])
    #expect(try await street.picture(.original).pixels == plain.pixels)

    for lighting in [LightingMode.original, .dynamic] {
        let baseline = try await street.picture(lighting)
        stage.setSurfaceLook("Upscaled", for: "Asphalt")
        let fine = try await street.picture(lighting)
        #expect(fine.road > baseline.road + 3)
        stage.setSurfaceLook("Layered", for: "Asphalt")
        let worn = try await street.picture(lighting)
        #expect(abs(worn.road - fine.road) > 1)
        // The sky and façades stay identical. Fog can change independently.
        let top = RoadPicture.width * 4 * (RoadPicture.height / 3)
        #expect(worn.pixels.prefix(top).elementsEqual(baseline.pixels.prefix(top)))
        try stage.setFog(.layered)
        let haze = try await street.picture(lighting)
        #expect(!haze.pixels.elementsEqual(worn.pixels))
        try stage.setFog(.off)
        #expect(try await street.picture(lighting).road != worn.road)
        try stage.setFog(.original)
        #expect(try await street.picture(lighting).pixels == worn.pixels)
        stage.setSurfaceLook(nil, for: "Asphalt")
        #expect(try await street.picture(lighting).pixels == baseline.pixels)
    }
    stage.setSurfaceLook("Layered", for: "Asphalt")
    try FileManager.default.removeItem(at: directory.appending(path: "Asphalt.png"))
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
    let resources = try TestDisc.combatAssets()
    let map = try TestDisc.map(.opening, loadStory: false)
    let world = World(map: map, combatAssets: resources)
    let stage = try Stage(mods: [HDTextures()], pictures: PictureFolders(streets: directory)) { _ in }
    let street = RoadScene(stage: stage, world: world, hero: resources.hero)
    stage.install(world)
    stage.setSurfaceLook("Upscaled", for: "Asphalt")
    let original = try await street.picture(.original)
    let dynamic = try await street.picture(.dynamic)
    #expect(stage.looks(of: "Asphalt") == ["Upscaled", "Layered", "Physical"])
    #expect(stage.lookNeedsEnhancedLighting("Physical", of: "Asphalt"))
    #expect(!stage.lookNeedsEnhancedLighting("Layered", of: "Asphalt"))
    // Upscaled looks as it does in Dynamic. Physical uses the baked maps.
    let painted = try await street.picture(.enhanced)
    stage.setSurfaceLook("Physical", for: "Asphalt")
    let enhanced = try await street.picture(.enhanced)
    #expect(abs(painted.road - dynamic.road) < abs(enhanced.road - dynamic.road))
    #expect(stage.output.scene.renderSettings.fog.isEnabled)
    #expect(stage.output.scene.renderSettings.shadow.isEnabled)

    // The original texture stays available, exactly as without the mod. In the other modes, Physical shows it too.
    let bare = RoadScene(stage: try Stage { _ in }, world: world, hero: resources.hero)
    // The first Enhanced frame of any stage can round one value differently from the later ones.
    _ = try await bare.picture(.enhanced)
    stage.setSurfaceLook(nil, for: "Asphalt")
    let originalTexture = try await street.picture(.enhanced)
    #expect(try await originalTexture.pixels == bare.picture(.enhanced).pixels)
    #expect(originalTexture.pixels != enhanced.pixels)
    stage.setSurfaceLook("Physical", for: "Asphalt")
    #expect(try await street.picture(.dynamic).pixels == bare.picture(.dynamic).pixels)
    #expect(try await street.picture(.enhanced).pixels == enhanced.pixels)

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
    stage.setSurfaceLook("Upscaled", for: "Asphalt")
    #expect(try await street.picture(.enhanced).pixels.elementsEqual(painted.pixels))
    #expect(try await street.picture(.dynamic).pixels.elementsEqual(dynamic.pixels))
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)
    #expect(try await street.picture(.original).pixels.elementsEqual(original.pixels))
    #expect(!stage.output.scene.renderSettings.shadow.isEnabled)

    stage.setSurfaceLook("Physical", for: "Asphalt")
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
