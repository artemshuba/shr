import SHCore

/// What each controller button does, by position. Both layouts steer with the left stick.
package struct PadMap: Equatable, Sendable {
    /// These have the same meaning in every configuration of the original.
    private static let fixedActions: [GamepadButton: [PlayerAction]] = [
        .up: [.move(.forward)], .down: [.move(.backward)], .left: [.move(.left)], .right: [.move(.right)],
        .leftShoulder: [.menu(.leftShoulder)], .rightShoulder: [.menu(.rightShoulder)],
        .leftTrigger: [.menu(.leftTrigger)], .rightTrigger: [.menu(.rightTrigger)],
    ]
    /// L3 and R3 have no default in the original. They and Select, which only the story needs for the inventory, stand
    /// in for the weapon keys of Combat Test.
    private static let practiceActions: [GamepadButton: [PlayerAction]] = [
        .options: [.nextWeapon], .rightStick: [.previousWeapon], .leftStick: [.reload],
    ]
    private static let modernActions: [GamepadButton: [PlayerAction]] = [
        .up: [.menu(.up), .menu(.map)], .down: [.menu(.down)],
        .left: [.menu(.left), .previousWeapon], .right: [.menu(.right), .nextWeapon],
        .leftShoulder: [.menu(.leftShoulder), .move(.stepLeft)],
        .rightShoulder: [.menu(.rightShoulder), .move(.stepRight)],
        .leftTrigger: [.menu(.leftTrigger), .aim], .rightTrigger: [.menu(.rightTrigger), .attack],
        .south: [.menu(.enter), .menu(.action), .accept, .interact], .east: [.menu(.cancel), .decline, .run],
        .west: [.reload], .north: [.flashlight], .options: [.menu(.inventory)],
        .leftStick: [.toggleRun], .rightStick: [.move(.farView)],
        .menu: [.menu(.enter), .accept, .skip, .pause],
    ]

    package var layout: PadLayout
    /// What the player has chosen for ``PadLayout/original``.
    package var bindings: PadBindings

    package init(_ layout: PadLayout, bindings: PadBindings = PadBindings.presets[0]) {
        self.layout = layout
        self.bindings = bindings
    }

    /// Everything that ``heldActions(in:)`` can return.
    package var continuousActions: Set<PlayerAction> {
        heldActions(in: GamepadState(buttons: Set(GamepadButton.allCases)))
    }

    /// One button can serve several moments. The host performs the first action it accepts, or all of a menu.
    package func actions(for button: GamepadButton) -> [PlayerAction] {
        switch layout {
        case .original:
            let bound = bindings.actions(of: PadButton(button)).flatMap(Self.actions)
            return (Self.fixedActions[button] ?? []) + bound + (Self.practiceActions[button] ?? [])
        case .modern: return Self.modernActions[button] ?? []
        }
    }

    private static func actions(for action: PadAction) -> [PlayerAction] {
        switch action {
        case .enter: [.menu(.enter), .accept]
        case .cancel: [.menu(.cancel), .decline]
        case .skip: [.skip]
        case .action: [.menu(.action), .interact, .attack]
        case .aim: [.aim]
        case .light: [.flashlight]
        case .run: [.run]
        case .view: [.move(.farView)]
        case .stepLeft: [.move(.stepLeft)]
        case .stepRight: [.move(.stepRight)]
        case .pause: [.pause]
        case .item: [.menu(.inventory)]
        case .map: [.menu(.map)]
        case .option: [.menu(.options)]
        }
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
