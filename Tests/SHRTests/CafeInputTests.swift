import Carbon.HIToolbox
import SH1Assets
import SH1Rendering
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game
@testable import SHR

/// The café after the talk, with Harry in front of the health drink by the flashlight.
@MainActor private func cafe() throws -> LocationSession {
    var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
    world.finishForExploration()
    // Map point 14.
    let place = SIMD2<Float>(4.95, -267.5)
    world.player.place(at: place - SIMD2(0.4, 0), facing: .pi / 2, collision: world.collision)
    return LocationSession(
        world: world, hero: try TestDisc.library().model("HERO"), stage: try Stage { _ in }, isMuted: true,
        onSoundFailure: { _ in }, onRequest: { _ in })
}

/// Presses a key the way the window does, with what the game accepts of its actions.
@MainActor private func press(_ code: Int, in game: LocationSession) throws {
    let actions = PlayerAction.performed(of: KeyBindings.actions(for: UInt16(code)).filter(game.accepts))
    try #require(!actions.isEmpty)
    for action in actions { game.input(action, down: true, from: .keyboard) }
    for _ in 0..<4 { game.tick(seconds: 1 / 60) }
    for action in actions { game.input(action, down: false, from: .keyboard) }
    for _ in 0..<4 { game.tick(seconds: 1 / 60) }
}

@MainActor @Test(.needsDisc, .needsMetal)
func keysAnswerAQuestion() throws {
    let game = try cafe()
    for _ in 0..<30 { game.tick(seconds: 1 / 60) }
    #expect(game.accepts(.attack) && !game.accepts(.decline) && game.choiceImage == nil && game.combatStatus == nil)

    try press(kVK_Return, in: game)
    for _ in 0..<600 where game.choiceImage == nil { game.tick(seconds: 1 / 60) }
    let first = try #require(game.choiceImage)
    #expect(game.subtitleImage != nil && game.accepts(.decline) && !game.accepts(.attack))

    // Down and up again, and then no.
    try press(kVK_ANSI_S, in: game)
    let second = try #require(game.choiceImage)
    #expect(first !== second)
    try press(kVK_ANSI_W, in: game)
    try press(kVK_Escape, in: game)
    #expect(game.choiceImage == nil && !game.accepts(.decline) && game.accepts(.attack))

    // The drink still lies there, and the second time he takes it.
    try press(kVK_Return, in: game)
    for _ in 0..<600 where game.choiceImage == nil { game.tick(seconds: 1 / 60) }
    try press(kVK_Return, in: game)
    #expect(game.choiceImage == nil && game.screen == nil && game.accepts(.attack))
}

@Test func keysServeSeveralMoments() {
    #expect(KeyBindings.actions(for: UInt16(kVK_Space)) == [.menu(.enter), .menu(.action), .accept, .skip, .attack])
    #expect(KeyBindings.actions(for: UInt16(kVK_Escape)) == [.menu(.cancel), .decline, .pause])
    #expect(KeyBindings.actions(for: UInt16(kVK_F1)).isEmpty)
}

@MainActor private func holdTheMainThread() { usleep(10_000) }

/// A picture of the movie may be on its way when the player skips the scene and the pictures are dropped.
@MainActor @Test(.needsDisc, .needsMetal)
func skippingDropsTheMovieWhileItLoads() async throws {
    let map = try TestDisc.map(.cafe), assets = try TestDisc.combatAssets()
    let hero = try TestDisc.library().model("HERO"), stage = try Stage { _ in }
    for pause in 0..<30 {
        let game = LocationSession(
            world: World(map: map, combatAssets: assets, isPractice: false), hero: hero, stage: stage, isMuted: true,
            onSoundFailure: { _ in }, onRequest: { _ in })
        for _ in 0..<4 { game.tick(seconds: 1 / 60) }
        try await Task.sleep(for: .milliseconds(5 + pause % 6))
        // The decoder goes on while the main thread is busy, so a picture is waiting for it now.
        holdTheMainThread()
        game.skipCutscene()
        for _ in 0..<30 { game.tick(seconds: 1 / 60) }
        #expect(game.movieImage == nil)
        try await Task.sleep(for: .milliseconds(5))
    }
}
