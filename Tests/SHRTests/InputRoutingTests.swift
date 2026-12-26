import SH1Game
import SH1Rendering
import SH1TestSupport
import SHCore
import Testing
@testable import SHR

/// Drives the loaded game the way the window and the controller do, without either.
@MainActor private struct Host {
    let defaults = MemoryDefaults()
    let session: Session
    var game: LocationSession { get throws { try #require(session.game) } }

    init(combat: Bool, layout: PadLayout = .original) async throws {
        session = Session(defaults: defaults, isMuted: true, saveFile: .temporary)
        session.padLayout = layout
        session.open(try #require(TestDisc.url), initial: .opening, combat: combat)
        while session.loading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.error == nil)
    }

    func pad(from previous: GamepadState = GamepadState(), _ state: GamepadState) {
        session.gamepad.onChange?(previous, state)
    }

    func run(_ updates: Int = 2) throws {
        for _ in 0..<updates { try game.tick(seconds: 1 / 60) }
    }
}

@MainActor @Test(.needsDisc, .needsMetal)
func devicesShareHeldActions() async throws {
    let host = try await Host(combat: true)
    let up = GamepadState(buttons: [.up])
    host.session.press(.move(.forward), on: .keyboard)
    #expect(try host.game.keys == [.forward])

    host.pad(up)
    try host.run()
    host.session.release(.move(.forward), on: .keyboard)
    #expect(try host.game.keys == [.forward])

    host.pad(from: up, GamepadState())
    try host.run()
    #expect(try host.game.keys.isEmpty)
}

@MainActor @Test(.needsDisc, .needsMetal)
func pauseHoldsTheGameAndKeepsTheHeldDirection() async throws {
    let host = try await Host(combat: true)
    let up = GamepadState(buttons: [.up])
    host.pad(up)
    try host.run()

    let menu = GamepadState(buttons: [.up, .menu])
    host.pad(from: up, menu)
    host.pad(from: menu, up)
    try host.run()
    #expect(host.session.isPaused)
    #expect(try host.game.pauseImage != nil && !host.game.isPaused && !host.game.inCutscene)
    #expect(!host.session.accepts(.attack) && host.session.accepts(.pause))
    let time = try host.game.world.sceneTime
    try host.run(30)
    #expect(try host.game.world.sceneTime == time)

    // The keyboard can resume what the controller paused.
    host.session.press(.pause, on: .keyboard)
    host.session.release(.pause, on: .keyboard)
    try host.run()
    #expect(!host.session.isPaused)
    #expect(try host.game.pauseImage == nil)
    #expect(try host.game.keys == [.forward])
}

@MainActor @Test(.needsDisc, .needsMetal)
func padSelectsWeaponsAndFires() async throws {
    let host = try await Host(combat: true)
    let options = GamepadState(buttons: [.options])
    host.pad(options)
    host.pad(from: options, GamepadState())
    try host.run(60)
    #expect(try host.game.combatStatus?.weapon == .shotgun)

    let fire = GamepadState(buttons: [.rightTrigger, .south])
    let rounds = try #require(try host.game.combatStatus?.rounds)
    host.pad(fire)
    try host.run(180)
    #expect(try #require(try host.game.combatStatus?.rounds) < rounds)
}

@MainActor @Test(.needsDisc, .needsMetal)
func startSkipsTheSceneWithoutPausing() async throws {
    let host = try await Host(combat: false)
    try host.run(300)
    #expect(try host.game.inCutscene)

    let start = GamepadState(buttons: [.menu], leftStick: [0, 1])
    host.pad(start)
    // The opening accepts a skip on its own schedule.
    try host.run(120)
    #expect(try !host.game.inCutscene && !host.session.isPaused)

    // The next press belongs to gameplay.
    host.pad(from: start, GamepadState(leftStick: [0, 1]))
    host.pad(from: GamepadState(leftStick: [0, 1]), start)
    try host.run()
    #expect(host.session.isPaused)
}

@MainActor @Test(.needsDisc, .needsMetal)
func modernTriggersAimAndFire() async throws {
    let host = try await Host(combat: true, layout: .modern)
    let rounds = try #require(try host.game.combatStatus?.rounds)
    host.pad(GamepadState(buttons: [.leftTrigger, .rightTrigger]))
    try host.run(180)
    #expect(try #require(try host.game.combatStatus?.rounds) < rounds)
    #expect(Session(defaults: host.defaults, saveFile: .temporary).padLayout == .modern)
}

@MainActor @Test(.needsDisc, .needsMetal)
func stickClickRunsUntilTheStickReturns() async throws {
    let host = try await Host(combat: true, layout: .modern)
    let forward = GamepadState(leftStick: [0, 1])
    let click = GamepadState(buttons: [.leftStick], leftStick: [0, 1])
    host.pad(forward)
    try host.run(30)
    #expect(try !host.game.isRunning)

    host.pad(from: forward, click)
    host.pad(from: click, forward)
    try host.run(30)
    #expect(try host.game.isRunning)

    // Crossing the center on the way to another side keeps the run.
    host.pad(from: forward, GamepadState())
    try host.run()
    #expect(try host.game.isRunning)
    host.pad(forward)
    try host.run()
    #expect(try host.game.isRunning)

    host.pad(from: forward, GamepadState())
    try host.run(20)
    host.pad(forward)
    #expect(try !host.game.isRunning)
}

@MainActor @Test(.needsDisc, .needsMetal)
func changingTheLayoutReleasesHeldButtons() async throws {
    let host = try await Host(combat: true)
    let run = GamepadState(buttons: [.west])
    host.pad(run)
    try host.run()
    #expect(try host.game.isRunning)

    host.session.padLayout = .modern
    try host.run()
    #expect(try !host.game.isRunning)
}

@MainActor @Test(.needsDisc, .needsMetal)
func movementStyleReachesTheGameAndIsKept() async throws {
    let host = try await Host(combat: true, layout: .modern)
    host.session.movement = .cameraRelative
    #expect(try host.game.movement == .cameraRelative)
    #expect(Session(defaults: host.defaults, saveFile: .temporary).movement == .cameraRelative)

    // Pulling back is an ordinary direction here, so the run goes on.
    let back = GamepadState(leftStick: [0, -1])
    host.pad(from: back, GamepadState(buttons: [.leftStick], leftStick: [0, -1]))
    try host.run()
    #expect(try host.game.isRunning)
}

@MainActor @Test(.needsDisc, .needsMetal)
func onlyTheModernStickSteersFreely() async throws {
    let host = try await Host(combat: true, layout: .modern)
    let game = try host.game, left = GamepadState(leftStick: [-1, 0])
    #expect(!game.steersFreely)
    host.pad(left)
    #expect(game.steersFreely)

    host.pad(from: left, GamepadState())
    #expect(game.steersFreely)
    host.session.press(.move(.left), on: .keyboard)
    #expect(!game.steersFreely)
    host.session.release(.move(.left), on: .keyboard)

    host.session.padLayout = .original
    host.pad(left)
    #expect(!game.steersFreely)
}

@MainActor @Test(.needsDisc, .needsMetal)
func mouseGlanceEndsWithTheDrag() async throws {
    let host = try await Host(combat: true)
    #expect(host.session.lookStyle == .limited)
    let game = try host.game
    game.look(horizontal: -3, vertical: 0)
    try host.run()
    #expect(game.glance == [1, 0])
    game.endLook()
    try host.run()
    #expect(game.glance == .zero)

    host.pad(GamepadState(rightStick: [-1, 0]))
    try host.run()
    #expect(game.glance == [-1, 0])

    host.session.lookStyle = .free
    #expect(game.lookStyle == .free)
    #expect(Session(defaults: host.defaults, saveFile: .temporary).lookStyle == .free)
}

@MainActor @Test(.needsDisc, .needsMetal)
func rightStickSwitchesTargetsWhileLocked() async throws {
    let host = try await Host(combat: true, layout: .modern)
    let aim = GamepadState(buttons: [.leftTrigger])
    host.pad(aim)
    try host.run(90)
    let game = try host.game
    #expect(game.isTargetLocked)

    // The stick belongs to the lock now, so the camera stays.
    host.pad(from: aim, GamepadState(buttons: [.leftTrigger], rightStick: [1, 0]))
    try host.run()
    #expect(game.glance == .zero)

    host.pad(from: aim, GamepadState())
    try host.run()
    #expect(!game.isTargetLocked)

    // The keyboard has no stick and keeps the original aim.
    host.session.press(.aim, on: .keyboard)
    try host.run(90)
    #expect(!game.isTargetLocked)
}

@MainActor @Test(.needsDisc, .needsMetal)
func modernAimStopsTheRun() async throws {
    let host = try await Host(combat: true, layout: .modern)
    let forward = GamepadState(leftStick: [0, 1])
    let click = GamepadState(buttons: [.leftStick], leftStick: [0, 1])
    host.pad(forward)
    host.pad(from: forward, click)
    host.pad(from: click, forward)
    try host.run()
    #expect(try host.game.isRunning)

    host.pad(from: forward, GamepadState(buttons: [.leftTrigger], leftStick: [0, 1]))
    try host.run()
    #expect(try !host.game.isRunning)
}

@MainActor @Test(.needsDisc, .needsMetal)
func flashlightWorksAtNightOnly() async throws {
    let host = try await Host(combat: true)
    #expect(try !host.game.accepts(.flashlight))
    var chosen = try host.game.graphics
    chosen.fog = .off
    chosen.lighting = .dynamic
    try host.game.setGraphics(chosen)

    var rules = try #require(try host.game.combatStatus?.rules)
    rules.time = .night
    try host.game.reset(combatRules: rules)
    #expect(try host.game.graphics == chosen)
    #expect(try host.game.combatStatus?.flashlight == true)

    host.session.press(.flashlight, on: .keyboard)
    host.session.release(.flashlight, on: .keyboard)
    try host.run()
    #expect(try host.game.combatStatus?.flashlight == false)
    let circle = GamepadState(buttons: [.east])
    host.pad(circle)
    host.pad(from: circle, GamepadState())
    try host.run()
    #expect(try host.game.combatStatus?.flashlight == true)

    // The options stay free at night. A restart keeps the night, and the day keeps the options.
    chosen.lighting = .original
    try host.game.setGraphics(chosen)
    #expect(try host.game.graphics == chosen)
    try host.game.reset()
    #expect(try host.game.combatStatus?.flashlight == true)
    rules.time = .day
    try host.game.reset(combatRules: rules)
    #expect(try host.game.graphics == chosen)
}
