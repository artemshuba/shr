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

/// Combat Test on the merry-go-round is the only fight with an inventory.
@MainActor @Test(.needsDisc, .enabled(if: hasMetal), arguments: [false, true])
func carouselOpensTheInventoryInCombatTest(withPad: Bool) async throws {
    let session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary)
    session.open(try #require(TestDisc.url), initial: .carousel, combat: true)
    while session.loading { try await Task.sleep(for: .milliseconds(10)) }

    let game = try #require(session.game)
    func run(_ updates: Int) { for _ in 0..<updates { game.tick(seconds: 1 / 60) } }
    func pressInventory() throws {
        let button = GamepadState(buttons: [.options])
        if withPad {
            session.gamepad.onChange?(GamepadState(), button)
            run(2)
            session.gamepad.onChange?(button, GamepadState())
        } else {
            let actions = KeyBindings.actions(for: UInt16(kVK_ANSI_I))
            session.press(try #require(actions.first(where: session.accepts)), on: .keyboard)
            run(2)
            for action in actions { session.release(action, on: .keyboard) }
        }
        run(40)
    }

    run(20)
    #expect(game.combatStatus != nil && !game.accepts(.interact))
    try pressInventory()
    #expect(game.showsMenu)
    try pressInventory()
    #expect(!game.showsMenu && game.accepts(.attack))
}

/// The talk after the rescue turns its lines on a press, unlike the rest of a fight.
@MainActor @Test(.needsDisc, .enabled(if: hasMetal))
func pressTurnsTheTalkOfTheRescue() throws {
    var world = World(
        map: try TestDisc.map(.carousel, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: .normal, opponents: .monsterCybil))
    for _ in 0..<30 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    world.events.setFlag(CarouselFlag.isTreated)
    // The two are out of the picture by then.
    let limit = 120 * 60
    for _ in 0..<limit where !(world.hidesHarry && world.subtitle != nil) {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }

    let game = LocationSession(
        world: world, hero: try TestDisc.library().model("HERO"), stage: try Stage { _ in }, isMuted: true,
        onSoundFailure: { _ in }, onRequest: { _ in })
    func run(_ updates: Int) { for _ in 0..<updates { game.tick(seconds: 1 / 60) } }
    func press() {
        game.input(.interact, down: true, from: .keyboard)
        run(2)
        game.input(.interact, down: false, from: .keyboard)
        run(10)
    }

    run(2)
    let line = try #require(game.subtitle)
    #expect(game.accepts(.interact) && !game.accepts(.menu(.inventory)) && !game.accepts(.attack))
    press()
    #expect(game.subtitle == line)
    press()
    #expect(game.subtitle != line)

    // A skip leaves the empty tent.
    game.skipCutscene()
    run(240)
    #expect(!game.inCutscene && game.subtitle == nil)
}
