import AtomicBase
import CoreGraphics
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

// Regressions of the pictures of the last scene, not evidence of fidelity.

/// The light over the child is behind the camera while Harry holds the baby, and lights him in both looks.
@Test(.needsDisc, .needsMetal, arguments: [LightingMode.original, .enhanced])
@MainActor func haloBehindTheEyeLightsTheScene(_ mode: LightingMode) async throws {
    let assets = try TestDisc.combatAssets()
    var world = World(
        map: try TestDisc.map(.nowhere, loadStory: false), combatAssets: assets,
        rules: CombatRules(opponents: .incubus))
    for _ in 0..<(120 * 60) where !world.inCutscene {
        world.encounter?.scene.direct(Incubus.self) { $0.hit(600 * 4096) }
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }
    /// Whether nothing of the light is in front of the camera.
    var isBehind: Bool {
        guard let halo = world.combat?.halo, !halo.isEmpty else { return false }

        let view = CameraView(world.camera)
        return halo.allSatisfy { simd_dot($0.near - view.eye, view.forward) < 0 }
    }
    for _ in 0..<(120 * 95) where !isBehind {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }
    let combat = try #require(world.combat)
    #expect(world.isStaged && isBehind)

    let stage = try Stage { _ in }
    stage.install(world)
    try stage.setLighting(mode)
    func light(_ combat: CombatScene) async throws -> Int {
        stage.render(
            camera: world.camera, fov: world.fieldOfView(gameplay: world.defaultFOV), player: world.visiblePlayer,
            hero: assets.hero, sceneTime: 0, combat: combat, figures: world.figures, moving: world.movingParts)
        let picture = try #require(
            await stage.output.renderImage(size: CGSize(width: 160, height: 120), shaderTime: 0))
        return picture.rgba8Pixels.reduce(0) { $0 + Int($1) }
    }
    _ = try await light(combat)
    let lit = try await light(combat)
    var dark = combat
    dark.halo = []
    let unlit = try await light(dark)
    // The lamps of Enhanced alone add a few hundredths.
    #expect(Double(lit) > 1.4 * Double(unlit), "\(lit) \(unlit)")
}
