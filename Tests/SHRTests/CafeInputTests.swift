import Carbon.HIToolbox
import Metal
import SH1Assets
import SH1Rendering
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game
@testable import SHR

private let hasMetal = MTLCreateSystemDefaultDevice() != nil

/// The café after the talk, with Harry in front of the health drink by the flashlight.
@MainActor private func cafe() throws -> LocationSession {
    var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
    world.finishForExploration()
    // Map point 14.
    let place = SIMD2<Float>(4.95, -267.5)
    world.player.place(at: place - SIMD2(0.4, 0), facing: .pi / 2, collision: world.collision)
    return LocationSession(
        world: world, hero: try TestDisc.library().model("HERO"), stage: try Stage { _ in }, isMuted: true,
        onSoundFailure: { _ in }, onLeaving: { _, _ in })
}

/// Presses a key the way the window does, with the first action that the game accepts.
@MainActor private func press(_ code: Int, in game: LocationSession) throws {
    let action = try #require(KeyBindings.actions(for: UInt16(code)).first(where: game.accepts))
    game.input(action, down: true, from: .keyboard)
    for _ in 0..<4 { game.tick(seconds: 1 / 60) }
    game.input(action, down: false, from: .keyboard)
    for _ in 0..<4 { game.tick(seconds: 1 / 60) }
}

@MainActor @Test(.needsDisc, .enabled(if: hasMetal))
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
    #expect(KeyBindings.actions(for: UInt16(kVK_Space)) == [.skip, .attack])
    #expect(KeyBindings.actions(for: UInt16(kVK_Escape)) == [.decline, .pause])
    #expect(KeyBindings.actions(for: UInt16(kVK_F1)).isEmpty)
}
