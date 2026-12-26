import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import Mods
@testable import SH1Game
@testable import SH1Rendering

private func bare(_: SIMD2<Int>) -> BloodSurface { BloodSurface(height: 0, material: 0) }

/// The option replaces the spray of a hit and nothing else.
@Test(.needsDisc, .needsMetal)
@MainActor func bloodReplacesTheSpray() async throws {
    let resources = try TestDisc.combatAssets()
    let start = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    var world = start
    let title = Blood().title
    let plain = try Stage { _ in }, bleeding = try Stage(mods: [Blood()]) { _ in }
    for stage in [plain, bleeding] { stage.install(world) }

    func pixels(_ stage: Stage, _ world: World) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        let size = CGSize(width: 560, height: 315)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }

    // The first frame of a stage may round a pixel differently.
    for stage in [plain, bleeding] { _ = try await pixels(stage, world) }

    // Before a hit, the option changes nothing.
    try bleeding.setMod(title, enabled: true)
    #expect(try await pixels(bleeding, world) == pixels(plain, world))

    world.combatKey(.attack, down: true)
    for _ in 0..<1200 where world.combat?.effects.wounds.latest.isEmpty != false {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }
    world.combatKey(.attack, down: false)
    try #require(world.combat?.effects.wounds.latest.isEmpty == false)
    for _ in 0..<6 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    let blood = try await pixels(bleeding, world)
    #expect(try await blood != pixels(plain, world))

    // A pause leaves it in the air.
    #expect(try await blood == pixels(bleeding, world))

    // Switched off, the sprites are back.
    try bleeding.setMod(title, enabled: false)
    #expect(try await pixels(bleeding, world) == pixels(plain, world))

    // A new encounter starts without blood.
    try bleeding.setMod(title, enabled: true)
    #expect(try await pixels(bleeding, start) == pixels(plain, start))
}

/// Blood is gone soon after a hit, and a saw that never stops does not fill the scene.
@Test(.needsDisc, .needsMetal)
@MainActor func bloodDoesNotPileUp() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let stage = try Stage(mods: [Blood()]) { _ in }
    let renderer = try #require(stage.output.runtime.renderer as? MetalRenderer)
    let effects = BloodEffects(in: StreetScene(map: map, origin: .zero, renderer: renderer))
    let camera = CameraPose(position: [0, 1.4, 0], yaw: 0, pitch: 0), view = CameraView(camera)
    var combat = CombatEffects(), random = CombatRandom()
    func hit() {
        combat.hit(
            at: [0, 1, -2], size: 2, owner: 0, anchor: [0, 1, -2.2], camera: camera, surface: bare, random: &random)
    }
    func update() { effects.update(StreetFrame(view: view, effects: combat, time: 0)) }

    // The first frame only takes note of the hits before it.
    hit()
    update()
    #expect(effects.sprays.isEmpty)

    for _ in 0..<100 {
        hit()
        update()
    }
    #expect(effects.sprays.count > 1 && effects.sprays.count <= 40)

    // A scene that cuts to another place clears it, and it bleeds on there.
    let step = CombatStep(delta: 4096 / 60, control: 0)
    combat.clearBlood()
    combat.advance(step, camera: camera, surface: bare, random: &random) { _ in .zero }
    hit()
    update()
    #expect(effects.sprays.count == 1)

    for _ in 0..<90 {
        combat.advance(step, camera: camera, surface: bare, random: &random) { _ in .zero }
        update()
    }
    #expect(effects.sprays.isEmpty)
}

/// A bullet throws blood out of both sides of a body, and a blow throws it away from the body.
@Test
func bloodFliesAlongTheBullet() {
    let view = CameraView(CameraPose(position: [0, 1, 4], yaw: 0, pitch: 0))
    let body = SIMD3<Float>(0, 1, 0), way = SIMD3<Float>(1, 0, 0)

    /// The middles along X, a tenth of a second after the hit.
    func places(at point: SIMD3<Float>, bullet: Wounds.Bullet?) -> [Float] {
        var wounds = Wounds()
        wounds.add(at: point, body: body, size: 3, blood: .groaner, bullet: bullet)
        var quads = [ParticleQuad]()
        for wound in wounds.latest {
            BloodSpray(wound).append(to: &quads, clock: 0.1, view: view, origin: .zero) { _ in .one }
        }
        return quads.map(\.middle.x)
    }

    let shot = places(at: [-0.2, 1, 0], bullet: Wounds.Bullet(weapon: .handgun, way: way))
    #expect(shot.contains { $0 > 0.3 } && shot.contains { $0 < -0.3 })
    let blow = places(at: [0.2, 1, 0], bullet: nil)
    #expect(blow.reduce(0, +) / Float(max(1, blow.count)) > 0.25)
}
