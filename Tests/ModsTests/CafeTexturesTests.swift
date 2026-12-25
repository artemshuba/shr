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
    let sheet = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3))
        .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    try CIContext().writePNGRepresentation(
        of: sheet, to: directory.appending(path: "CafeMaterials.png"), format: .RGBA8,
        colorSpace: CGColorSpaceCreateDeviceRGB())
    return directory
}

/// Without a square picture, and in every other location, the textures of the disc stay as they are.
@Test func cafeTexturesNeedTheirPicture() throws {
    let square = try pictures(), wide = try pictures(width: 128)
    defer { for folder in [square, wide] { try? FileManager.default.removeItem(at: folder) } }
    let mod = CafeTextures()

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
    let detail = try #require(CafeTextures().detail(of: .cafe, pictures: folder))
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

/// The option exists only with the picture. It is on at first, and both presets can change it.
@Test(.needsDisc, .needsMetal)
@MainActor func cafeTexturesAreAnOption() throws {
    let folder = try pictures()
    defer { try? FileManager.default.removeItem(at: folder) }
    let title = CafeTextures.title, world = World(map: try TestDisc.map(.cafe, loadStory: false))
    let stage = try Stage(rooms: [CafeTextures()], pictures: PictureFolders(rooms: folder)) { _ in }

    stage.install(world)
    #expect(stage.modTitles == [title] && stage.shownModTitles == [title])
    #expect(!stage.modNeedsEnhancedLighting(title))
    #expect(stage.settings(for: .enhanced)[mod: title] && !stage.settings(for: .original)[mod: title])
    try stage.setMod(title, enabled: false)
    try stage.setMod(title, enabled: true)

    try FileManager.default.removeItem(at: folder)
    stage.install(world)
    #expect(stage.modTitles.isEmpty && stage.shownModTitles.isEmpty)
}
