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

/// A shot at the shops leaves debris for a second and a mark for good, only while the option is on.
@Test(.needsDisc, .needsMetal)
@MainActor func surfaceImpactsAnswerAStrayShot() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let start = World(map: try disc.map(.opening, loadStory: false), combatAssets: resources)
    var world = start
    let title = SurfaceImpacts().title
    let plain = try Stage { _ in }, answering = try Stage(mods: [SurfaceImpacts()]) { _ in }
    for stage in [plain, answering] { stage.install(world) }
    try answering.setMod(title, enabled: true)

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
    #expect(bulletMarks(answering) == 1 && bulletMarks(plain) == 0)

    // The same moment twice gives the same picture and no second mark.
    #expect(try await pixels(answering, world) == pixels(answering, world))
    #expect(bulletMarks(answering) == 1)

    // Switched off, the street is as if nothing had happened. Switched on, it does not answer old shots.
    try answering.setMod(title, enabled: false)
    #expect(try await pixels(answering, world) == pixels(plain, world))
    try answering.setMod(title, enabled: true)
    #expect(try await pixels(answering, world) == pixels(plain, world))
    #expect(bulletMarks(answering) == 0)

    // A new encounter starts on a clean street, and other locations have no such option.
    #expect(try await pixels(answering, start) == pixels(plain, start))
    answering.install(World(map: start.map))
    #expect(answering.modTitles.isEmpty)
    #expect(throws: StreetMods.ModError.self) { try answering.setMod(title, enabled: true) }
}

/// Long shooting keeps a limited number of marks. The oldest shrink away, and only while the game runs.
@Test(.needsDisc, .needsMetal)
@MainActor func oldBulletMarksGiveWay() throws {
    let map = try TestDisc.library().map(.opening, loadStory: false)
    let stage = try Stage { _ in }
    let renderer = try #require(stage.output.runtime.renderer as? MetalRenderer)
    let impacts = StreetImpacts(in: StreetScene(map: map, origin: .zero, renderer: renderer))
    let view = CameraView(CameraPose(position: [-10, 1.4, -152], yaw: -.pi / 2, pitch: 0))
    let pellets = GunAttack.shotgun.pellets
    var shots = StrayShots()

    func update() {
        impacts.update(StreetFrame(view: view, strayShots: shots))
    }
    /// A shell into the brick wall.
    func fire() {
        for pellet in 0..<pellets {
            let spread = SIMD3(0, Float(pellet % 4) * 0.1, Float(pellet / 4) * 0.1)
            shots.add([-12, 0, 0], from: [-10, 1.35, -152] + spread, weapon: .shotgun)
        }
        update()
    }
    func wait(_ seconds: Double) {
        shots.advance(CombatStep(delta: Int(seconds * 4096), control: 0))
        update()
    }

    // The first frame only takes note of the shots before it.
    update()
    let full = ImpactMarks.capacity / pellets
    for _ in 0..<full { fire() }
    #expect(impacts.marks.count == full * pellets)
    wait(60)
    #expect(impacts.marks.count == full * pellets)

    // Those over the limit stay for a moment, then leave exactly the limit.
    fire()
    let crowded = (full + 1) * pellets
    #expect(crowded > ImpactMarks.capacity && impacts.marks.count == crowded)
    update()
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

/// The marks that the scene holds, including those that are shrinking.
@MainActor private func bulletMarks(_ stage: Stage) -> Int {
    func find(_ node: Node) -> Node? {
        node.name == "Bullet marks" ? node : node.children.lazy.compactMap(find).first
    }
    // Two triangles each.
    return (find(stage.output.scene.root)?.getComponent(MeshComponent.self)?.mesh.vertices.count ?? 0) / 6
}
