import Metal
import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SH1Rendering
@testable import SHR

private let hasMetal = MTLCreateSystemDefaultDevice() != nil

/// A paused game has no next frame to bring back what a change of graphics takes away.
@MainActor @Test(.needsDisc, .enabled(if: hasMetal))
func pausedGameShowsNewGraphics() throws {
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources)
    let game = LocationSession(
        world: world, hero: resources.hero, stage: try Stage { _ in }, isMuted: true, onSoundFailure: { _ in },
        onLeaving: { _, _ in })
    game.isPaused = true

    for preset in [GraphicsPreset.enhanced, .original] {
        try game.setGraphics(game.stage.settings(for: preset))
        #expect(game.preset == preset && game.stage.harry.isInstalled)
    }
}
