import SHCore
import SH1Assets
import Testing
@testable import SH1Game

// DEFAULT_CONTROLLER_CONFIGS[0], settings_reset.c 43–58, PAL branch.
@Test func padFollowsTheOriginalLayout() {
    let layout: [(GamepadButton, [PlayerAction])] = [
        (.south, [.menu(.action), .interact, .attack]), (.west, [.menu(.cancel), .run]),
        (.east, [.menu(.cancel), .decline, .flashlight]), (.north, [.menu(.map)]),
        (.rightTrigger, [.aim]), (.leftTrigger, [.move(.farView)]),
        (.leftShoulder, [.menu(.leftShoulder), .move(.stepLeft)]),
        (.rightShoulder, [.menu(.rightShoulder), .move(.stepRight)]),
        (.menu, [.menu(.enter), .skip, .pause]), (.options, [.menu(.inventory), .nextWeapon]),
    ]
    let pad = PadLayout.original
    for (button, actions) in layout { #expect(pad.actions(for: button) == actions) }

    #expect(pad.button(for: .aim) == .rightTrigger && pad.button(for: .select(.pipe)) == nil)
}

@Test func onlyContinuousActionsAreHeld() {
    let state = GamepadState(buttons: [.south, .west, .up, .menu, .rightTrigger])
    #expect(PadLayout.original.heldActions(in: state) == [.run, .aim, .move(.forward)])
    #expect(PadLayout.modern.heldActions(in: state).isEmpty)
    #expect(PadLayout.original.continuousActions.count == 9)
}

@Test func modernLayoutKeepsEveryAction() {
    let pad = PadLayout.modern
    #expect(pad.button(for: .aim) == .leftTrigger && pad.button(for: .attack) == .rightTrigger)

    // The left stick covers the four directions that the D-pad gives up.
    let directions: Set<PlayerAction> = [.move(.forward), .move(.backward), .move(.left), .move(.right)]
    let original = Set(GamepadButton.allCases.flatMap { PadLayout.original.actions(for: $0) })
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
