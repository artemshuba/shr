import SHCore

/// The buttons of the original pad, by their bits in `e_ControllerFlags`.
package enum PadButton: Int, CaseIterable, Sendable {
    case select, leftStick, rightStick, start
    case up, right, down, left
    case leftTrigger, rightTrigger, leftShoulder, rightShoulder
    case triangle, circle, cross, square

    /// The same button of any controller, by its position.
    package init(_ button: GamepadButton) {
        self =
            switch button {
            case .south: .cross
            case .east: .circle
            case .west: .square
            case .north: .triangle
            case .up: .up
            case .down: .down
            case .left: .left
            case .right: .right
            case .leftShoulder: .leftShoulder
            case .rightShoulder: .rightShoulder
            case .leftTrigger: .leftTrigger
            case .rightTrigger: .rightTrigger
            case .leftStick: .leftStick
            case .rightStick: .rightStick
            case .menu: .start
            case .options: .select
            }
    }

    var isDirection: Bool {
        switch self {
        case .up, .right, .down, .left: true
        default: false
        }
    }
}
