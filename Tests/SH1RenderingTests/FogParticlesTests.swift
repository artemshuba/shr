import SHRendering
import SH1Assets
import Foundation
import Metal
import SH1Game
import Testing
@testable import SH1Rendering

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil && MTLCreateSystemDefaultDevice() != nil))
@MainActor func outdoorFogModes() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let hero = try disc.model("HERO")
    let stage = try Stage { _ in }

    func pixels(at time: Float) async throws -> [UInt8] {
        let frame = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: time)
        return try #require(frame).rgba8Pixels
    }

    for location in [Location.opening, .town] {
        let map = try disc.map(location)
        var world = World(map: map)
        world.skipOpening()
        stage.install(map)
        stage.render(camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: hero)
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
        // Leave the mesh attached when changing maps.
    }
    stage.install(try disc.map(.cafe))
    #expect(!stage.supportsLayeredFog)
    #expect(throws: FogParticles.FogError.unavailable) { try stage.setFog(.layered) }
}
