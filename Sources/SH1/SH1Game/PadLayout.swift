import SHCore

/// What each controller button does, by position. Both layouts steer with the left stick.
package enum PadLayout: String, CaseIterable, Sendable {
    /// DEFAULT_CONTROLLER_CONFIGS[0] for PAL, settings_reset.c 43–58.
    ///
    /// Triangle (map) stays free until that feature exists.
    /// L3 and R3 have no default in the original. They and Select, which opens the
    /// inventory there, stand in for the weapon keys of Combat Test.
    case original
    /// Custom. The triggers aim and attack, and running leaves the right thumb on the camera.
    /// View and the vertical D-pad stay free for the map and items.
    case modern

    private static let originalActions: [GamepadButton: [PlayerAction]] = [
        .up: [.move(.forward)], .down: [.move(.backward)], .left: [.move(.left)], .right: [.move(.right)],
        .leftShoulder: [.move(.stepLeft)], .rightShoulder: [.move(.stepRight)],
        .leftTrigger: [.move(.farView)], .rightTrigger: [.aim],
        .south: [.interact, .attack], .west: [.run], .east: [.decline, .flashlight],
        .menu: [.skip, .pause],
        .options: [.nextWeapon], .rightStick: [.previousWeapon], .leftStick: [.reload],
    ]
    private static let modernActions: [GamepadButton: [PlayerAction]] = [
        .left: [.previousWeapon], .right: [.nextWeapon],
        .leftShoulder: [.move(.stepLeft)], .rightShoulder: [.move(.stepRight)],
        .leftTrigger: [.aim], .rightTrigger: [.attack],
        .south: [.interact], .east: [.decline, .run], .west: [.reload], .north: [.flashlight],
        .leftStick: [.toggleRun], .rightStick: [.move(.farView)],
        .menu: [.skip, .pause],
    ]

    /// Everything that ``heldActions(in:)`` can return.
    package var continuousActions: Set<PlayerAction> {
        heldActions(in: GamepadState(buttons: Set(GamepadButton.allCases)))
    }

    /// One button can serve several moments. The host performs the first action it accepts.
    package func actions(for button: GamepadButton) -> [PlayerAction] {
        let actions =
            switch self {
            case .original: Self.originalActions
            case .modern: Self.modernActions
            }
        return actions[button] ?? []
    }

    /// The first button bound to `action`, for on-screen hints.
    package func button(for action: PlayerAction) -> GamepadButton? {
        GamepadButton.allCases.first { actions(for: $0).contains(action) }
    }

    /// The continuous actions that `state` holds down.
    package func heldActions(in state: GamepadState) -> Set<PlayerAction> {
        Set(state.buttons.flatMap { actions(for: $0) }.filter(\.isContinuous))
    }
}
