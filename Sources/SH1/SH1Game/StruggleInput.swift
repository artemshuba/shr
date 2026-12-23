import SHCore

/// g_Player_HasMoveInput and g_Player_HasActionInput while Harry is held.
/// Directions, side steps, aim, run and action all count, but only on the
/// update that sees them go down. Several presses on one update count once.
struct StruggleInput: Sendable {
    enum Button: Hashable, Sendable {
        case move(Control), aim, run, action
    }

    private var down = Set<Button>()
    private var pressed = false

    static func buttons(controls: Set<Control>, aim: Bool, run: Bool, action: Bool) -> Set<Button> {
        var buttons = Set(controls.filter { $0 != .farView }.map(Button.move))
        if aim { buttons.insert(.aim) }
        if run { buttons.insert(.run) }
        if action { buttons.insert(.action) }
        return buttons
    }

    /// A press between two controller polls waits for the next one.
    mutating func sample(_ buttons: Set<Button>, poll: Bool) -> Bool {
        if !buttons.isSubset(of: down) { pressed = true }
        down = buttons
        guard poll else { return false }

        defer { pressed = false }
        return pressed
    }
}
