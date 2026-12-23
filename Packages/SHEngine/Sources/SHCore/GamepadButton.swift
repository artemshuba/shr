/// Buttons by position, so that one set of bindings fits every controller.
/// `south` is A on an Xbox pad and Cross on a PlayStation pad.
public enum GamepadButton: Sendable, Hashable, CaseIterable {
    case south, east, west, north
    case up, down, left, right
    case leftShoulder, rightShoulder, leftTrigger, rightTrigger
    case leftStick, rightStick
    /// The right center button: Menu, Options or Start.
    case menu
    /// The left center button: View, Create or Select.
    case options
}
