import AtomicBase
import CoreGraphics
import SH1Assets
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

private let size = CGSize(width: 320, height: 240)

/// The room with its light and fire, in the original look.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomPicture() async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }
    stage.install(world)
    #expect(!stage.hasFog && !stage.supportsNight && !stage.supportsLayeredFog)

    func picture(_ camera: CameraPose, pit: FirePit?, player: TownPlayer? = nil) async throws -> [UInt8] {
        stage.render(
            camera: camera, fov: world.defaultFOV, player: player, hero: resources.hero, sceneTime: 0,
            combat: world.combat, pit: pit)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
    for _ in 0..<120 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    // From above and from the start.
    let above = CameraPose(position: [19.7, 9, 19.6], yaw: 0, pitch: 1.5)
    let pit = try #require(world.pit)
    // One channel of the first frame differs from every later one.
    _ = try await picture(above, pit: pit)
    let burning = try await picture(above, pit: pit)

    // The picture is the same again. Harry stands out of sight, and the light stays over the pit.
    #expect(try await picture(above, pit: pit) == burning)
    let harry = try await picture(above, pit: pit, player: world.visiblePlayer)
    let middle = (x: 100..<220, y: 70..<170)
    #expect(brightness(harry, x: middle.x, y: middle.y) == brightness(burning, x: middle.x, y: middle.y))

    // The flames light the middle, and only that.
    let fire = try #require(nodes(under: stage.output.scene.root).first { $0.name == "Pit fire" })
    #expect(fire.isVisible)
    fire.isVisible = false
    let dark = try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    let flames = (x: 142..<178, y: 102..<138)
    #expect(brightness(burning, x: flames.x, y: flames.y) > 3 * brightness(dark, x: flames.x, y: flames.y))
    #expect(brightness(burning, x: 0..<40, y: 0..<40) == brightness(dark, x: 0..<40, y: 0..<40))

    // No flashlight, so nothing shines into the camera.
    #expect(!nodes(under: stage.output.scene.root).contains { $0.name == "Lens flare" })
}

/// The original lays the grey of its brightness screen over the whole picture, also where the room ends.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomEndsWithoutAnEdge() async throws {
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }
    stage.install(world)

    /// The darkest and the brightest value in the emptiness above the wall, and the darkest of the whole picture.
    func levels() async throws -> [UInt8] {
        for _ in 0..<2 {
            stage.render(
                camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                sceneTime: 0, combat: world.combat, pit: world.pit)
            _ = await stage.output.renderImage(size: size, shaderTime: 0)
        }
        let pixels = try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
        let corner = (0..<10).flatMap { y in (0..<40).flatMap { x in color(of: pixels, x: x, y: y) } }
        let all = (0..<Int(size.height)).flatMap { y in
            (0..<Int(size.width)).flatMap { x in color(of: pixels, x: x, y: y) }
        }
        return [try #require(corner.min()), try #require(corner.max()), try #require(all.min())]
    }

    // Three whole steps of 8, where white is 248.
    let grey: UInt8 = 25
    #expect(try await levels() == [grey, grey, grey])
    try stage.setLighting(.enhanced)
    #expect(try await levels() == [0, 0, 0])
    try stage.setLighting(.original)
    #expect(try await levels() == [grey, grey, grey])
}

/// Another map takes the room's light and fire away.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomGivesWayToTheStreet() async throws {
    let resources = try TestDisc.combatAssets()
    let street = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let room = World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources)

    func picture(_ stage: Stage) async throws -> [UInt8] {
        for _ in 0..<2 {
            stage.render(
                camera: street.camera, fov: street.defaultFOV, player: street.visiblePlayer, hero: resources.hero,
                sceneTime: 0, combat: street.combat)
            _ = await stage.output.renderImage(size: size, shaderTime: 0)
        }
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
    let fresh = try Stage { _ in }
    fresh.install(street)
    let stage = try Stage { _ in }
    stage.install(room)
    try stage.setLighting(.enhanced)
    stage.render(
        camera: room.camera, fov: room.defaultFOV, player: room.visiblePlayer, hero: resources.hero, sceneTime: 0,
        combat: room.combat, pit: room.pit)
    stage.install(street)

    #expect(stage.supportsNight && stage.hasFog)
    #expect(try await picture(stage) == (try await picture(fresh)))
}

@MainActor private func nodes(under root: Node) -> [Node] {
    root.children + root.children.flatMap(nodes)
}

private func color(of pixels: [UInt8], x: Int, y: Int) -> ArraySlice<UInt8> {
    let start = (y * Int(size.width) + x) * 4
    return pixels[start..<start + 3]
}

private func brightness(_ pixels: [UInt8], x: Range<Int>, y: Range<Int>) -> Int {
    let width = Int(size.width)
    var sum = 0
    for row in y {
        for column in x {
            let start = (row * width + column) * 4
            sum += pixels[start..<start + 3].reduce(0) { $0 + Int($1) }
        }
    }
    return sum / (x.count * y.count)
}
