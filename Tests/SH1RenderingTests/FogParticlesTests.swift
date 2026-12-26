import SH1TestSupport
import SHRendering
import SH1Assets
import Foundation
import Metal
import SH1Game
import Testing
@testable import SH1Rendering

@Test(.needsDisc, .enabled(if: MTLCreateSystemDefaultDevice() != nil))
@MainActor func outdoorFogModes() async throws {
    let disc = try TestDisc.library()
    let hero = try disc.model("HERO")
    let stage = try Stage { _ in }

    func pixels(at time: Float) async throws -> [UInt8] {
        let frame = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: time)
        return try #require(frame).rgba8Pixels
    }

    // Character meshes already belong to the scene. Showing actors must
    // leave the floor geometry alone in all three locations.
    func showActors(in world: World) throws {
        stage.install(world)
        let scene = stage.output.scene
        let map = try #require(scene.root.children.first { $0.name == world.map.location.title })
        let count = map.children.count
        let player = try #require(world.visiblePlayer)
        stage.render(camera: world.camera, fov: world.defaultFOV, player: player, hero: hero, cheryl: world.cheryl)
        #expect(map.children.count == count)
        #expect(!scene.renderSettings.shadow.isEnabled)
    }

    for location in [Location.opening, .town] {
        let map = try TestDisc.map(location)
        var world = World(map: map)
        world.controlHarry(false)
        world.controlHarry(true)
        try showActors(in: world)
        try #require(stage.supportsLayeredFog)
        let original = try await pixels(at: 0)
        try stage.setFog(.layered)
        let still = try await pixels(at: 0)
        let later = try await pixels(at: 5)
        #expect(still != original)
        #expect(still != later)
        try stage.setFog(.off)
        let clear = try await pixels(at: 0)
        #expect(clear != original)
        try stage.setFog(.original)
        let restored = try await pixels(at: 0)
        #expect(restored == original)
        // Reusing the mesh must neither duplicate nor randomize its layers.
        try stage.setFog(.layered)
        let repeated = try await pixels(at: 0)
        #expect(repeated == still)
        if let cheryl = world.cheryl {
            var close = world.camera
            close.position = cheryl.position + [0, 0.8, 3]
            close.yaw = 0
            close.pitch = 0
            stage.render(camera: close, fov: 55, player: nil, hero: hero, cheryl: cheryl)
            let visible = try await pixels(at: 0)
            stage.render(camera: close, fov: 55, player: nil, hero: hero)
            let absent = try await pixels(at: 0)
            #expect(visible != absent)
        }
        // Leave the mesh attached when changing maps.
    }
    var cafe = World(map: try TestDisc.map(.cafe))
    cafe.controlHarry(true)
    try showActors(in: cafe)
    #expect(stage.supportsLayeredFog)

    stage.install(
        World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: try TestDisc.combatAssets()))
    #expect(!stage.supportsLayeredFog)
    #expect(throws: FogParticles.FogError.unavailable) { try stage.setFog(.layered) }
}
