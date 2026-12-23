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
    let map = try TestDisc.library().map(.opening, loadStory: false)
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

/// A shot at the shops leaves debris for a second and a mark for good, only while the option is on.
@Test(.needsDisc, .needsMetal)
@MainActor func surfaceImpactsAnswerAStrayShot() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let start = World(map: try disc.map(.opening, loadStory: false), combatAssets: resources)
    var world = start
    let plain = try Stage { _ in }, answering = try Stage { _ in }
    for stage in [plain, answering] { stage.install(world) }
    try answering.setSurfaceImpacts(true, combat: world.combat)

    func advance(_ ticks: Int, _ controls: Set<Control> = []) {
        for _ in 0..<ticks { world.advance(seconds: 1.0 / 120, controls: controls, running: false) }
    }
    func pixels(_ stage: Stage, _ world: World) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
        let size = CGSize(width: 560, height: 315)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }

    // Turn to the shops and walk up to them. The option alone changes nothing.
    advance(62, [.right])
    advance(170, [.forward])
    #expect(try await pixels(answering, world) == pixels(plain, world))

    world.combatKey(.attack, down: true)
    for _ in 0..<240 where world.combat?.strayShots.shots.isEmpty == true { advance(1) }
    world.combatKey(.attack, down: false)
    try #require(world.combat?.strayShots.shots.count == 1)
    advance(10)
    #expect(try await pixels(answering, world) != pixels(plain, world))
    #expect(answering.bulletMarks == 1 && plain.bulletMarks == 0)

    // The same moment twice gives the same picture and no second mark.
    #expect(try await pixels(answering, world) == pixels(answering, world))
    #expect(answering.bulletMarks == 1)

    // Switched off, the street is as if nothing had happened. Switched on, it does not answer old shots.
    try answering.setSurfaceImpacts(false, combat: world.combat)
    #expect(try await pixels(answering, world) == pixels(plain, world))
    try answering.setSurfaceImpacts(true, combat: world.combat)
    #expect(try await pixels(answering, world) == pixels(plain, world))
    #expect(answering.bulletMarks == 0)

    // A new encounter starts on a clean street, and other locations have no such option.
    #expect(try await pixels(answering, start) == pixels(plain, start))
    answering.install(World(map: start.map))
    #expect(!answering.supportsSurfaceImpacts)
    #expect(throws: SurfaceImpacts.ImpactError.self) { try answering.setSurfaceImpacts(true, combat: nil) }
}

/// Long shooting keeps a limited number of marks. The oldest shrink away, and only while the game runs.
@Test(.needsDisc, .needsMetal)
@MainActor func oldBulletMarksGiveWay() throws {
    let map = try TestDisc.library().map(.opening, loadStory: false)
    let impacts = SurfaceImpacts(parent: Node(name: "Test"), batches: map.batches, fog: true, after: nil)
    let view = ImpactBurst.View(eye: [-10, 1.4, -152], right: [0, 0, -1], up: [0, 1, 0])
    let pellets = GunAttack.shotgun.pellets
    var shots = StrayShots()

    /// A shell into the brick wall.
    func fire() {
        for pellet in 0..<pellets {
            let spread = SIMD3(0, Float(pellet % 4) * 0.1, Float(pellet / 4) * 0.1)
            shots.add([-12, 0, 0], from: [-10, 1.35, -152] + spread, weapon: .shotgun)
        }
        impacts.update(shots, view: view, origin: .zero)
    }
    func wait(_ seconds: Double) {
        shots.advance(CombatStep(delta: Int(seconds * 4096), control: 0))
        impacts.update(shots, view: view, origin: .zero)
    }

    let full = ImpactMarks.capacity / pellets
    for _ in 0..<full { fire() }
    #expect(impacts.marks.count == full * pellets)
    wait(60)
    #expect(impacts.marks.count == full * pellets)

    // Those over the limit stay for a moment, then leave exactly the limit.
    fire()
    let crowded = (full + 1) * pellets
    #expect(crowded > ImpactMarks.capacity && impacts.marks.count == crowded)
    impacts.update(shots, view: view, origin: .zero)
    wait(ImpactMarks.retirement / 2)
    #expect(impacts.marks.count == crowded)
    wait(ImpactMarks.retirement)
    #expect(impacts.marks.count == ImpactMarks.capacity)

    // However fast the shots come, only the last moment's marks exceed the limit.
    for _ in 0..<30 {
        fire()
        wait(0.5)
    }
    #expect(impacts.marks.count <= ImpactMarks.capacity + 4 * pellets)
    wait(ImpactMarks.retirement)
    #expect(impacts.marks.count == ImpactMarks.capacity)
}
