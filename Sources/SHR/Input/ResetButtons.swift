import SHCore

/// The buttons that lead back to the main menu from anywhere: MainLoop_ShouldWarmReset.
struct ResetButtons {
    private static let held: Set<GamepadButton> = [.options, .menu]
    /// Nothing else may be down with these.
    private static let pressed: [Set<GamepadButton>] = [
        [.options, .menu, .leftShoulder, .rightShoulder, .leftTrigger, .rightTrigger], [.menu, .north, .west],
    ]
    /// Seconds that the first two have to stay down.
    private static let time = 2.0

    private var elapsed = 0.0
    private var last = Set<GamepadButton>()

    /// - Returns: Whether the player wants to go back.
    mutating func update(_ buttons: Set<GamepadButton>, seconds: Double) -> Bool {
        defer { last = buttons }

        elapsed = buttons.isSuperset(of: Self.held) ? elapsed + seconds : 0
        return elapsed > Self.time || buttons != last && Self.pressed.contains(buttons)
    }
}
