import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

/// The visible street tells its materials apart, from the front only.
@Test(.needsDisc)
func streetRaysFindTheVisibleSurface() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    for batch in map.batches {
        #expect(batch.surfaces.count * 3 == batch.corners.count, "\(batch.texture)")
        #expect(batch.overlaySurfaces.count * 3 == batch.overlays.count, "\(batch.texture)")
    }

    let street = StreetRay(map.batches)
    let targets: [(origin: SIMD3<Float>, delta: SIMD3<Float>, surface: MapSurface)] = [
        ([-10, 1.35, -152], [-12, 0, 0], .masonry),
        ([-6, 1.35, -153], [2, -2.2, -5], .masonry),
        ([-6, 1.35, -160.3], [-12, 0.2, -1], .metal),
        ([-6, 1.35, -146], [-12, -0.6, -1.8], .wood),
    ]
    for (origin, delta, surface) in targets {
        let hit = try #require(street.first(from: origin, along: delta))
        #expect(hit.surface == surface)
        #expect(simd_dot(hit.normal, delta) < 0)
        #expect(hit.color.max() > 0 && hit.color.max() < 1)
        // The point lies on the ray, and nothing solid comes before it.
        let reached = simd_distance(hit.point, origin) / simd_length(delta)
        #expect(simd_distance(origin + delta * reached, hit.point) < 1e-3)
        #expect(street.first(from: origin, along: delta * (reached * 0.99)) == nil)
    }
    #expect(street.first(from: [-6, 1.35, -153], along: [0, 12, 0]) == nil)
}

/// A preset offers only what the location supports. The original one is the untouched look.
@Test(.needsDisc, .needsMetal)
@MainActor func presetsFollowTheLocation() throws {
    let resources = try TestDisc.combatAssets()
    let stage = try Stage { _ in }

    stage.install(World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources))
    let combat = stage.settings(for: .enhanced)
    #expect(stage.settings(for: .original) == GraphicsSettings())
    #expect(combat.lighting == .enhanced && combat.shadows == .soft)
    #expect(combat.fog == .layered)

    stage.install(World(map: try TestDisc.map(.opening, loadStory: false)))
    let story = stage.settings(for: .enhanced)
    #expect(story.lighting == .enhanced)

    stage.install(World(map: try TestDisc.map(.town, loadStory: false)))
    let town = stage.settings(for: .enhanced)
    #expect(town.fog == .layered && town.lighting == .enhanced)

    stage.install(World(map: try TestDisc.map(.cafe, loadStory: false)))
    let cafe = stage.settings(for: .enhanced)
    // Its light comes from a mod, and this stage has none.
    #expect(cafe.fog == .original && cafe.lighting == .original && !stage.supportsEnhancedLighting)

    stage.install(World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources))
    let room = stage.settings(for: .enhanced)
    #expect(room.fog == .original && room.lighting == .enhanced)
}

/// The last ticks of a spray leave squares of fog in the original. Enhanced lighting lets the blood fade out.
@Test(.needsDisc, .needsMetal)
@MainActor func sprayFadesUnderEnhancedLighting() async throws {
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }
    stage.install(world)
    let particles = try #require(stage.combatParticles)
    #expect(!particles.fadesSmoothly)

    let camera = world.camera, origin = SIMD3<Float>(0, 0, -160)
    let level = cos(camera.pitch)
    let forward = SIMD3(sin(camera.yaw) * level, -sin(camera.pitch), -cos(camera.yaw) * level)
    func spray(ticks: Int) -> CombatEffects {
        var random = CombatRandom(), effects = CombatEffects()
        let bare = BloodSurface(height: 0, material: 0)
        effects.hit(
            at: camera.position + forward * 2, size: 3, owner: 0, anchor: .zero, camera: camera,
            surface: { _ in bare }, random: &random)
        for _ in 0..<ticks {
            effects.advance(
                CombatStep(vCount: 625), camera: camera, surface: { _ in bare }, random: &random,
                center: { _ in .zero })
        }
        return effects
    }
    func pixels(_ effects: CombatEffects, smooth: Bool) async throws -> [UInt8] {
        stage.render(camera: camera, fov: world.defaultFOV, player: nil, hero: resources.hero)
        particles.fadesSmoothly = smooth
        particles.update(effects, view: CameraView(camera, origin: origin), origin: origin, fog: true)
        let size = CGSize(width: 560, height: 315)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
    func changes(_ image: [UInt8], from base: [UInt8]) -> Int {
        zip(image, base).filter { abs(Int($0) - Int($1)) > 5 }.count
    }
    func brighter(_ image: [UInt8], than base: [UInt8]) -> Int {
        zip(image, base).filter { Int($0) - Int($1) > 5 }.count
    }

    let base = try await pixels(CombatEffects(), smooth: false)
    let fresh = spray(ticks: 4), fading = spray(ticks: 31)
    #expect(fresh.sprites.count == 3 && fading.sprites.count == 3)
    #expect(changes(try await pixels(fresh, smooth: true), from: base) > 200)

    // The blood itself only darkens, so whatever is brighter is fog.
    let original = try await pixels(fading, smooth: false), smooth = try await pixels(fading, smooth: true)
    #expect(brighter(original, than: base) > 200)
    #expect(brighter(smooth, than: base) == 0)
    #expect(changes(smooth, from: base) * 4 < changes(original, from: base))

    try stage.setLighting(.enhanced)
    #expect(particles.fadesSmoothly)
    try stage.setLighting(.dynamic)
    #expect(!particles.fadesSmoothly)
}
