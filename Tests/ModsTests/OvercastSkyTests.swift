import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import Mods
@testable import SH1Game
@testable import SH1Rendering

/// The overcast sky is a live-frame effect of Enhanced and leaves no trace once it is off.
@Test(.needsDisc, .needsMetal)
@MainActor func overcastSkyBrightensAboveTheFog() async throws {
    let resources = try TestDisc.combatAssets()
    let map = try TestDisc.map(.opening, loadStory: false)
    let world = World(map: map, combatAssets: resources)
    let title = OvercastSky().title
    let stage = try Stage(mods: [OvercastSky()]) { _ in }, bare = try Stage { _ in }
    for stage in [stage, bare] { stage.install(world) }

    /// A frame as the window shows it. Unlike a still, it has a scene depth to read.
    func livePicture(_ mode: LightingMode, of stage: Stage) async throws -> SkyPicture {
        try stage.setLighting(mode)
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
        let renderer = try #require(stage.output.runtime.renderer as? MetalRenderer)
        renderer.applySceneRenderSettings(stage.output.scene.renderSettings)
        let image = try #require(
            await renderer.renderAccumulatedImage(
                scene: stage.output.scene, camera: stage.output.camera, size: SkyPicture.size, frames: 1))
        return SkyPicture(pixels: image.rgba8Pixels)
    }

    // The first frame of a stage may round a pixel differently.
    for stage in [stage, bare] { _ = try await livePicture(.original, of: stage) }

    // Enhanced alone has the same fog everywhere, with or without the mod in the build. The sky rises above it.
    let original = try await livePicture(.original, of: stage)
    let flat = try await livePicture(.enhanced, of: stage)
    #expect(try await livePicture(.enhanced, of: bare).pixels == flat.pixels)
    try stage.setMod(title, enabled: true)
    let overcast = try await livePicture(.enhanced, of: stage)
    #expect(overcast.top > flat.top + 60)

    // The fog switch hides the sky and brings it back.
    try stage.setFog(.off)
    #expect(try await livePicture(.enhanced, of: stage).top < overcast.top - 60)
    try stage.setFog(.original)
    #expect(try await livePicture(.enhanced, of: stage).pixels == overcast.pixels)

    // The other modes ignore it, and Enhanced returns to its flat fog.
    #expect(stage.modNeedsEnhancedLighting(title))
    #expect(try await livePicture(.original, of: stage).pixels == original.pixels)
    #expect(try await livePicture(.enhanced, of: stage).pixels == overcast.pixels)
    try stage.setMod(title, enabled: false)
    #expect(try await livePicture(.enhanced, of: stage).pixels == flat.pixels)

    // A new location starts over.
    try stage.setMod(title, enabled: true)
    stage.install(world)
    #expect(try await livePicture(.enhanced, of: stage).pixels == flat.pixels)
}

private struct SkyPicture {
    static let size = CGSize(width: 560, height: 315)

    let pixels: [UInt8]

    /// The mean 8-bit value of the topmost rows, where the fog hides the town.
    var top: Double {
        let rows = 8, count = rows * Int(Self.size.width)
        let sum = (0..<count * 4).filter { $0 % 4 != 3 }.reduce(0) { $0 + Int(pixels[$1]) }
        return Double(sum) / Double(3 * count)
    }
}
