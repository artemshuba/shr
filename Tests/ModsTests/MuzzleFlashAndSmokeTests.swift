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
    let id = MuzzleFlashAndSmoke().id
    let plain = try Stage { _ in }, burning = try Stage(mods: [MuzzleFlashAndSmoke()]) { _ in }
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
    try burning.setMod(id, enabled: true)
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
    try burning.setMod(id, enabled: false)
    #expect(try await pixels(burning, world) == pixels(plain, world))

    // A new encounter starts in clean air.
    try burning.setMod(id, enabled: true)
    #expect(try await pixels(burning, start) == pixels(plain, start))
}

/// Interiors where Harry can shoot have the option too, unlike those for the streets of the town.
@Test(.needsDisc, .needsMetal)
@MainActor func gunfireWorksIndoors() throws {
    let resources = try TestDisc.combatAssets()
    let stage = try Stage(mods: EnabledMods.street) { _ in }
    let id = MuzzleFlashAndSmoke().id
    let cafe = try TestDisc.map(.cafe, loadStory: false)
    stage.install(World(map: cafe, combatAssets: resources))
    #expect(stage.modIDs == [HDTextures.id, BulletImpacts().id, id, BloodSpray().id, GroundedFeet().id])
    try stage.setMod(id, enabled: true)

    // Without a weapon there is nothing to replace.
    stage.install(World(map: cafe))
    #expect(!stage.modIDs.contains(id))
}

/// Smoke thins out by itself, moves with the wind while the game runs, and never fills the scene.
@Test(.needsDisc, .needsMetal)
@MainActor func gunSmokeDriftsAndFades() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let stage = try Stage(mods: [MuzzleFlashAndSmoke()]) { _ in }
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

/// A wall stops the smoke, even with the muzzle in the wall and the wind blowing at it.
@Test(.needsDisc)
func wallsStopTheSmoke() throws {
    let street = StreetRay(try TestDisc.map(.opening, loadStory: false).batches)
    // The brick wall of the shops, which faces +X.
    let eye = SIMD3<Float>(-10, 1.35, -152), wall = try #require(street.first(from: eye, along: [-12, 0, 0])).point.x

    // Zero would point at the ground.
    let level = 1024

    /// The smoke of a shell along X, one second later.
    func smoke(from x: Float, yaw: Int, wind: SIMD2<Float>) -> [SIMD3<Float>] {
        var effects = CombatEffects(), random = CombatRandom()
        effects.shoot(at: [x, eye.y, eye.z], yaw: yaw, pitch: level, weapon: .shotgun, random: &random)
        var puffs = effects.discharges.latest.flatMap { SmokePuff.puffs(of: $0, in: street) }
        for step in 1...60 {
            let age = Float(step) / 60
            for index in puffs.indices { puffs[index].blow(wind, age: age, seconds: 1 / 60, in: street) }
        }
        return puffs.map { $0.position(age: 1) }
    }

    let toWall = CombatEffects.Flash.direction(yaw: 1024, pitch: level).x < 0 ? 1024 : 3072
    for gap: Float in [-0.1, 0.2, 0.6] {
        for wind in [SIMD2<Float>.zero, [-2, 0]] {
            let places = smoke(from: wall + gap, yaw: toWall, wind: wind)
            #expect(!places.isEmpty && places.allSatisfy { $0.x > wall && $0.x < wall + 1.5 }, "\(gap) \(wind)")
        }
    }

    // In the open it flies on.
    let free = smoke(from: wall + 1, yaw: 4096 - toWall, wind: .zero)
    #expect((free.map(\.x).max() ?? 0) > wall + 2)
}

/// The noise continues over its edges, since the shader repeats it.
@Test
func cloudNoiseHasNoSeam() {
    let picture = CloudNoise.picture(), side = picture.width
    func value(_ x: Int, _ y: Int) -> Int { Int(picture.bytes[(y * side + x) * 4]) }
    let steps = (0..<side).map { abs(value(side - 1, $0) - value(0, $0)) }
    let inner = (0..<side).map { abs(value(side / 2, $0) - value(side / 2 + 1, $0)) }
    #expect(steps.max() ?? 255 <= (inner.max() ?? 0) + 12)
    #expect(picture.bytes.count == side * side * 4)
}
