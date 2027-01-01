import SH1TestSupport
import SHRendering
import SH1Assets
import Foundation
import Metal
@testable import SH1Game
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

/// The original fills its rooms with fog by day. Enhanced thins it there, and the clouds of the layered fog stay outside.
@Test(.needsDisc, .needsMetal)
@MainActor func enhancedThinsTheFogOfRoomsByDay() async throws {
    let hero = try TestDisc.library().model("HERO")
    var world = World(
        map: try TestDisc.map(Location(MapName(2, 4))), combatAssets: try TestDisc.combatAssets(), isPractice: false)
    for _ in 0..<20 { world.advance(seconds: 1.0 / 30, controls: [], running: false) }
    let light = try #require(world.mapLight)
    #expect(light.environment.hasFog && world.isIndoors)

    let stage = try Stage { _ in }
    stage.install(world)

    func pixels(isIndoors: Bool = true, at time: Float = 0) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: hero,
            day: DayLight(preset: light, sunlight: .zero), isIndoors: isIndoors)
        let frame = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: time)
        return try #require(frame).rgba8Pixels
    }
    func density() -> Float { stage.output.scene.renderSettings.fog.density }

    let original = try await pixels()
    #expect(try await pixels(isIndoors: false) == original)

    try stage.setLighting(.enhanced)
    let hazy = try await pixels(), inRoom = density()
    let street = try await pixels(isIndoors: false)
    #expect(hazy != street && inRoom > 0 && inRoom < density())
    #expect(try await pixels() == hazy)

    // The clouds drift in the street and leave the room as it is.
    try stage.setFog(.layered)
    #expect(try await pixels() == hazy)
    #expect(try await pixels(at: 5) == hazy)
    #expect(try await pixels(isIndoors: false) != street)
    #expect(try await pixels() == hazy)

    try stage.setFog(.off)
    #expect(try await pixels() != hazy)
    #expect(!stage.output.scene.renderSettings.fog.isEnabled)

    // The fog of the original comes back with its light.
    try stage.setLighting(.original)
    try stage.setFog(.original)
    #expect(try await pixels() == original)
}

/// The street behind the windows of the bus keeps the fog of the original in Enhanced, and the option turns it off.
@Test(.needsDisc, .needsMetal)
@MainActor func theStreetBehindTheBusKeepsItsFog() async throws {
    let hero = try TestDisc.library().model("HERO")
    let bus = SIMD2<Float>(-100, -22)
    var world = World(map: try TestDisc.map(.townHouses), combatAssets: try TestDisc.combatAssets(), isPractice: false)
    world.player.place(at: bus, facing: 0, collision: world.collision)
    let light = try #require(world.mapLight)
    let stage = try Stage { _ in }
    stage.install(world)
    try stage.setLighting(.enhanced)

    // From the seats through a window on the left.
    var camera = world.camera
    camera.position = [bus.x, 2.3, bus.y]
    camera.yaw = -.pi / 2
    camera.pitch = 0

    func pixels() async throws -> [UInt8] {
        stage.render(
            camera: camera, fov: 60, player: world.visiblePlayer, hero: hero,
            day: DayLight(preset: light, sunlight: .zero), isIndoors: true, hidesHarry: true)
        let frame = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0)
        return try #require(frame).rgba8Pixels
    }

    let foggy = try await pixels()
    try stage.setFog(.off)
    let clear = try await pixels()
    #expect(clear != foggy)
    try stage.setFog(.original)
    #expect(try await pixels() == foggy)
}
