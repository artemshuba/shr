import SHCore
import SH1Assets
import Testing
@testable import SH1Game

// DEFAULT_CONTROLLER_CONFIGS[0], settings_reset.c 43–58, PAL branch.
@Test func padFollowsTheOriginalLayout() {
    let layout: [(GamepadButton, [PlayerAction])] = [
        (.south, [.menu(.enter), .accept, .menu(.action), .interact, .attack]),
        (.west, [.menu(.cancel), .decline, .run]),
        (.east, [.menu(.cancel), .decline, .flashlight]), (.north, [.menu(.cancel), .decline, .menu(.map)]),
        (.rightTrigger, [.menu(.rightTrigger), .aim]), (.leftTrigger, [.menu(.leftTrigger), .move(.farView)]),
        (.leftShoulder, [.menu(.leftShoulder), .move(.stepLeft)]),
        (.rightShoulder, [.menu(.rightShoulder), .move(.stepRight)]),
        (.menu, [.menu(.enter), .accept, .skip, .pause]), (.options, [.menu(.inventory), .nextWeapon]),
    ]
    let pad = PadMap(.original)
    for (button, actions) in layout { #expect(pad.actions(for: button) == actions) }
}

@Test func onlyContinuousActionsAreHeld() {
    let state = GamepadState(buttons: [.south, .west, .up, .menu, .rightTrigger])
    #expect(PadMap(.original).heldActions(in: state) == [.run, .aim, .move(.forward)])
    #expect(PadMap(.modern).heldActions(in: state).isEmpty)
    #expect(PadMap(.original).continuousActions.count == 9)
}

@Test func modernLayoutKeepsEveryAction() {
    let pad = PadMap(.modern)
    #expect(pad.button(for: .aim) == .leftTrigger && pad.button(for: .attack) == .rightTrigger)

    // The left stick covers the four directions that the D-pad gives up.
    let directions: Set<PlayerAction> = [.move(.forward), .move(.backward), .move(.left), .move(.right)]
    let original = Set(GamepadButton.allCases.flatMap { PadMap(.original).actions(for: $0) })
    let modern = Set(GamepadButton.allCases.flatMap { pad.actions(for: $0) })
    #expect(original.subtracting(modern) == directions)
    // It is also the pad of the menus there, which the original layout has as its directions.
    let menus: Set<PlayerAction> = [.menu(.up), .menu(.down), .menu(.left), .menu(.right)]
    #expect(modern.subtracting(original) == menus.union([.toggleRun]))
}

@Test func toggledRunEndsAtTheCenter() {
    #expect(PlayerStick(tilt: [0, 1]).sustainsRun(.original) && PlayerStick(tilt: [1, 0]).sustainsRun(.original))
    // Running backward is a jump in the original style and a plain direction on screen.
    #expect(!PlayerStick(tilt: [0, -1]).sustainsRun(.original))
    #expect(PlayerStick(tilt: [0, -1]).sustainsRun(.cameraRelative))
    for style in MovementStyle.allCases { #expect(!PlayerStick.neutral.sustainsRun(style)) }
}

@Test func weaponsCycleFromThePendingChoice() {
    var range = RangeFixture(distance: 3)
    func pending() -> Weapon? { range.scene.arms.input.selection }

    #expect(range.scene.weapon == .handgun)
    range.scene.cycleWeapon(by: 1)
    #expect(pending() == .shotgun)
    range.scene.cycleWeapon(by: 1)
    #expect(pending() == .pipe)
    for _ in 1...3 { range.scene.cycleWeapon(by: -1) }
    #expect(pending() == .drill)
    range.scene.cycleWeapon(by: 1)
    #expect(pending() == .handgun)
}

@Test func boundButtonsFollowTheirActions() {
    let type = PadMap(.original, bindings: PadBindings.presets[1])
    #expect(type.button(for: .aim) == .rightShoulder && type.button(for: .move(.stepRight)) == .rightTrigger)

    // A button of the game gives up its old action, and one of the menus keeps both.
    var map = PadMap(.original)
    #expect(map.bindings.toggle(.triangle, for: .option) == .accepted)
    #expect(map.actions(for: .north) == [.menu(.cancel), .decline, .menu(.options)])
    #expect(map.bindings.toggle(.cross, for: .run) == .refused(by: .action))
    #expect(map.actions(for: .south).contains(.interact))
    // A text asks for the buttons that enter, whatever else they do.
    #expect(map.bindings.toggle(.cross, for: .enter) == .accepted)
    #expect(map.actions(for: .south) == [.menu(.action), .interact, .attack])
}

/// A menu looks at one button under all of its names.
@Test func buttonsDoWhatTheMomentAsksFor() {
    #expect(
        PlayerAction.performed(of: [.menu(.enter), .menu(.action), .interact]) == [.menu(.enter), .menu(.action)])
    #expect(PlayerAction.performed(of: [.menu(.up), .menu(.map)]) == [.menu(.up)])
    #expect(PlayerAction.performed(of: [.interact, .attack]) == [.interact, .attack])
    #expect(PlayerAction.performed(of: [.accept, .interact, .attack]) == [.accept])
    #expect(PlayerAction.performed(of: [.accept, .skip, .pause]) == [.accept, .skip])
    #expect(PlayerAction.performed(of: [.skip, .pause]) == [.skip] && PlayerAction.performed(of: []).isEmpty)
}
