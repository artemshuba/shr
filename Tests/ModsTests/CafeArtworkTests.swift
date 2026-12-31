import AtomicBase
import CoreImage
import Foundation
import SH1Assets
import SH1Game
import SH1TestSupport
import Testing
import simd
@testable import Mods
@testable import SH1Rendering

/// A folder with a plain sheet, so that the tests do not need the player's picture.
private func pictures(width: Int = 64, height: Int = 64) throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    try writePicture(width: width, height: height, to: directory.appending(path: "CafeMaterials.png"))
    return directory
}

private func writePicture(width: Int, height: Int, to file: URL) throws {
    let picture = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3))
        .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    try CIContext().writePNGRepresentation(
        of: picture, to: file, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
}

/// Without a square picture, and in every other location, the textures of the disc stay as they are.
@Test func cafeTexturesNeedTheirPicture() throws {
    let square = try pictures(), wide = try pictures(width: 128)
    defer { for folder in [square, wide] { try? FileManager.default.removeItem(at: folder) } }
    let mod = HDTextures()

    let detail = try #require(mod.detail(of: .cafe, pictures: square))
    #expect(Set(detail.surfaces.map(\.palette)) == Set(CafeSurface.allCases.flatMap(\.palettes)))
    #expect(mod.detail(of: .cafe, pictures: wide) == nil)
    #expect(mod.detail(of: .cafe, pictures: square.appending(path: "Missing")) == nil)
    #expect(mod.detail(of: .cafe, pictures: nil) == nil)
    for location in TestDisc.locations where location != .cafe {
        #expect(mod.detail(of: location, pictures: square) == nil)
    }
}

/// Every pattern has its place in the café, and the tiles continue from one triangle of the floor to the next.
@Test(.needsDisc)
func cafeSurfaceAssignments() throws {
    let folder = try pictures()
    defer { try? FileManager.default.removeItem(at: folder) }
    let map = try TestDisc.map(.cafe, loadStory: false)
    let detail = try #require(HDTextures().detail(of: .cafe, pictures: folder))
    let surfaces = RoomSurfaces(CafeLight().lighting(of: .cafe), detail: detail)

    var seen = Set<TexturePalette>(), floor = [SIMD3<Float>: SIMD2<Float>](), repeatedCorners = 0
    // The windows have parts of their own, which change in the story.
    for batch in map.batches + map.props.flatMap(\.batches) {
        for corners in [batch.corners, batch.overlays] where !corners.isEmpty {
            let groups = surfaces.groups(corners, batch: batch)
            #expect(groups.reduce(0) { $0 + $1.corners.count } == corners.count)
            for group in groups {
                #expect(group.corners.count.isMultiple(of: 3))
                guard let surface = group.detail else { continue }

                seen.insert(surface.palette)
                guard CafeSurface.floor.palettes.contains(surface.palette) else { continue }

                for corner in group.corners {
                    let place = surface.coordinates(corner, batch.atlas)
                    if let previous = floor.updateValue(place, forKey: corner.position) {
                        #expect(previous == place)
                        repeatedCorners += 1
                    }
                }
            }
        }
    }
    #expect(repeatedCorners > 0)
    #expect(seen == Set(CafeSurface.allCases.flatMap(\.palettes)))
}

/// The light of the room does not need the patterns, and the street outside has neither.
@Test(.needsDisc)
func cafeKeepsItsFinishesWithoutPatterns() throws {
    let map = try TestDisc.map(.cafe, loadStory: false)
    let light = try #require(CafeLight().lighting(of: .cafe))
    let surfaces = RoomSurfaces(light, detail: nil)
    var rough = Set<Float>()
    for batch in map.batches where !batch.corners.isEmpty {
        for group in surfaces.groups(batch.corners, batch: batch) {
            #expect(group.detail == nil && (group.finish == nil) == light.outside.contains(batch.texture))
            if let finish = group.finish { rough.insert(finish.roughness) }
        }
    }
    #expect(rough == [0.35, 0.45, 0.5, 0.85])
}

/// The artwork is off until the player turns it on, and nothing is read before that. The switch is there without a
/// picture too, since it also covers the streets.
@Test(.needsDisc, .needsMetal)
@MainActor func cafeArtworkWaitsForItsSwitch() throws {
    let folder = try pictures()
    defer { try? FileManager.default.removeItem(at: folder) }
    let id = HDTextures.id, world = World(map: try TestDisc.map(.cafe, loadStory: false))
    let stage = try Stage(mods: [HDTextures()], rooms: [HDTextures()], pictures: PictureFolders(rooms: folder)) { _ in }
    func strengths() -> Set<Float> {
        func descendants(_ node: Node) -> [Node] { node.children + node.children.flatMap(descendants) }
        let shaders = descendants(stage.output.scene.root).compactMap {
            $0.getComponent(MeshComponent.self)?.material as? ShaderMaterial
        }
        return Set(shaders.filter { $0.shaderID == RoomDetail.shaderID }.map(\.parameters.vector4.x))
    }

    stage.install(world)
    #expect(stage.modIDs == [id] && strengths() == [0])
    #expect(stage.settings(for: .enhanced)[mod: id] && !stage.settings(for: .original)[mod: id])
    #expect(!stage.settings(for: GraphicsChoices())[mod: id])
    try stage.setMod(id, enabled: true)
    #expect(strengths() == [CafePatterns.strength])
    try stage.setMod(id, enabled: false)
    #expect(strengths() == [0])

    try FileManager.default.removeItem(at: folder)
    stage.install(world)
    #expect(stage.modIDs == [id] && strengths().isEmpty)
}

/// A picture of another size, missing or not looked through leaves its palette to the next best one.
@Test func cafeArtworkFallsBackByPalette() throws {
    let folder = try pictures()
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.removeItem(at: folder.appending(path: "CafeMaterials.png"))
    func write(_ index: [[String: Any]], to name: String) throws -> URL {
        let directory = folder.appending(path: name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try JSONSerialization.data(withJSONObject: index).write(to: directory.appending(path: "index.json"))
        return directory
    }

    // The sixth has another size, the seventh is missing, and nobody has looked at the tenth.
    let interior = try write(
        [4, 6, 7, 10].map { ["page": "THRCF1", "index": $0, "bounds": [0, 0, 32, 32], "width": 256, "height": 256] },
        to: "Interior")
    for (index, height) in [(4, 256), (6, 16), (10, 256)] {
        try writePicture(width: 256, height: height, to: interior.appending(path: "THRCF1-\(index).png"))
    }
    let sheets = try write(
        [["page": "THRCF1", "file": "THRCF1.png", "side": 512, "palettes": [4, 6, 7, 10]]], to: "Atlases")
    try writePicture(width: 512, height: 512, to: sheets.appending(path: "THRCF1.png"))

    let detail = try #require(HDTextures().detail(of: .cafe, pictures: folder))
    #expect(detail.surfaces.map(\.palette.index) == [4, 6, 7])
    #expect(detail.surfaces.map(\.mode) == [.replaceColor, .multiply, .multiply])
    #expect(detail.surfaces.allSatisfy { $0.layer.reference != nil })
}
