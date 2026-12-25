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

/// The option replaces the flash and the smoke of a shot and nothing else.
@Test(.needsDisc, .needsMetal)
@MainActor func gunfireReplacesTheSpritesOfAShot() async throws {
    let resources = try TestDisc.combatAssets()
    let start = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    var world = start
    let title = Gunfire().title
    let plain = try Stage { _ in }, burning = try Stage(mods: [Gunfire()]) { _ in }
    for stage in [plain, burning] { stage.install(world) }

    func pixels(_ stage: Stage, _ world: World) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        let size = CGSize(width: 560, height: 315)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
    func advance(_ ticks: Int) {
        for _ in 0..<ticks { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    }

    // Before a shot, the option changes nothing.
    advance(60)
    #expect(try await pixels(burning, world) == pixels(plain, world))
    try burning.setMod(title, enabled: true)
    #expect(try await pixels(burning, world) == pixels(plain, world))

    world.combatKey(.attack, down: true)
    for _ in 0..<240 where world.combat?.effects.flash == nil { advance(1) }
    world.combatKey(.attack, down: false)
    try #require(world.combat?.effects.flash != nil)
    #expect(try await pixels(burning, world) != pixels(plain, world))

    // A pause leaves the smoke where it is.
    advance(20)
    let smoke = try await pixels(burning, world)
    #expect(try await smoke != pixels(plain, world))
    #expect(try await smoke == pixels(burning, world))

    // Switched off, the sprites are back. Switched on, it does not answer old shots.
    try burning.setMod(title, enabled: false)
    #expect(try await pixels(burning, world) == pixels(plain, world))

    // A new encounter starts in clean air.
    try burning.setMod(title, enabled: true)
    #expect(try await pixels(burning, start) == pixels(plain, start))
}

/// Interiors where Harry can shoot have the option too, unlike those for the streets.
@Test(.needsDisc, .needsMetal)
@MainActor func gunfireWorksIndoors() throws {
    let resources = try TestDisc.combatAssets()
    let stage = try Stage(mods: EnabledMods.street) { _ in }
    let title = Gunfire().title
    let cafe = try TestDisc.map(.cafe, loadStory: false)
    stage.install(World(map: cafe, combatAssets: resources))
    #expect(stage.modTitles == [title])
    try stage.setMod(title, enabled: true)

    // Without a weapon there is nothing to replace.
    stage.install(World(map: cafe))
    #expect(!stage.modTitles.contains(title))
}

/// Smoke thins out by itself, moves with the wind while the game runs, and never fills the scene.
@Test(.needsDisc, .needsMetal)
@MainActor func gunSmokeDriftsAndFades() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let stage = try Stage(mods: [Gunfire()]) { _ in }
    let renderer = try #require(stage.output.runtime.renderer as? MetalRenderer)
    let effects = GunfireEffects(in: StreetScene(map: map, origin: .zero, renderer: renderer))
    let camera = CameraPose(position: [0, 1.4, 0], yaw: 0, pitch: 0), view = CameraView(camera)
    var combat = CombatEffects(), random = CombatRandom()

    func update(wind: SIMD2<Float> = .zero) {
        var frame = StreetFrame(view: view, effects: combat, time: 0)
        frame.wind = { _ in wind }
        effects.update(frame)
    }
    func wait(_ seconds: Double, wind: SIMD2<Float> = .zero) {
        for _ in 0..<Int(seconds * 60) {
            combat.advance(
                CombatStep(delta: 4096 / 60, control: 0), camera: camera,
                surface: { _ in BloodSurface(height: 0, material: 0) }, random: &random
            ) { _ in .zero }
            update(wind: wind)
        }
    }
    func shoot() { combat.shoot(at: [0, 1.4, -1], yaw: 0, pitch: 0, weapon: .shotgun, random: &random) }
    /// Of the middle of the smoke, along the wind.
    func drift() -> Float {
        let places = effects.puffs.map { $0.position(age: Float(combat.discharges.clock - $0.time)).x }
        return places.reduce(0, +) / Float(max(1, places.count))
    }

    // The first frame only takes note of the shots before it.
    shoot()
    update()
    #expect(effects.puffs.isEmpty)

    shoot()
    update()
    let count = effects.puffs.count, calm = drift()
    #expect(count > 0)
    wait(0.5, wind: [2, 0])
    let blown = drift()
    #expect(blown > calm + 0.2)

    // The same moment again moves nothing.
    update(wind: [2, 0])
    #expect(drift() == blown)

    wait(4)
    #expect(effects.puffs.isEmpty)
    for _ in 0..<40 {
        shoot()
        update()
    }
    #expect(effects.puffs.count > count && effects.puffs.count <= 120)
}

/// The noise continues over its edges, since the shader repeats it.
@Test
func smokeNoiseHasNoSeam() {
    let picture = SmokeNoise.picture(), side = picture.width
    func value(_ x: Int, _ y: Int) -> Int { Int(picture.bytes[(y * side + x) * 4]) }
    let steps = (0..<side).map { abs(value(side - 1, $0) - value(0, $0)) }
    let inner = (0..<side).map { abs(value(side / 2, $0) - value(side / 2 + 1, $0)) }
    #expect(steps.max() ?? 255 <= (inner.max() ?? 0) + 12)
    #expect(picture.bytes.count == side * side * 4)
}
