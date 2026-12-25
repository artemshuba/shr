import SHCore

/// What each controller button does, by position. Both layouts steer with the left stick.
package enum PadLayout: String, CaseIterable, Sendable {
    /// DEFAULT_CONTROLLER_CONFIGS[0] for PAL, settings_reset.c 43–58.
    ///
    /// L3 and R3 have no default in the original. They and Select, which only the story needs for the
    /// inventory, stand in for the weapon keys of Combat Test.
    case original
    /// Custom. The triggers aim and attack, and running leaves the right thumb on the camera.
    /// View opens the inventory, and up on the D-pad the paper map.
    case modern

    private static let originalActions: [GamepadButton: [PlayerAction]] = [
        .up: [.move(.forward)], .down: [.move(.backward)], .left: [.move(.left)], .right: [.move(.right)],
        .leftShoulder: [.menu(.leftShoulder), .move(.stepLeft)],
        .rightShoulder: [.menu(.rightShoulder), .move(.stepRight)],
        .leftTrigger: [.move(.farView)], .rightTrigger: [.aim],
        .south: [.menu(.action), .interact, .attack], .west: [.menu(.cancel), .run],
        .east: [.menu(.cancel), .decline, .flashlight], .north: [.menu(.map)],
        .menu: [.menu(.enter), .skip, .pause],
        .options: [.menu(.inventory), .nextWeapon], .rightStick: [.previousWeapon], .leftStick: [.reload],
    ]
    private static let modernActions: [GamepadButton: [PlayerAction]] = [
        .up: [.menu(.up), .menu(.map)], .down: [.menu(.down)],
        .left: [.menu(.left), .previousWeapon], .right: [.menu(.right), .nextWeapon],
        .leftShoulder: [.menu(.leftShoulder), .move(.stepLeft)],
        .rightShoulder: [.menu(.rightShoulder), .move(.stepRight)],
        .leftTrigger: [.aim], .rightTrigger: [.attack],
        .south: [.menu(.action), .interact], .east: [.menu(.cancel), .decline, .run], .west: [.reload],
        .north: [.flashlight], .options: [.menu(.inventory)],
        .leftStick: [.toggleRun], .rightStick: [.move(.farView)],
        .menu: [.menu(.enter), .skip, .pause],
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
