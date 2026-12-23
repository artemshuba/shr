import SHCore

/// Camera-relative movement for one step: where Harry should face, and the original controls that walk there.
struct MoveHeading: Sendable {
    let yaw: Float
    let stick: PlayerStick

    /// Sidesteps and the look ahead stay with Harry.
    func controls(from controls: Set<Control>) -> Set<Control> {
        controls.subtracting([.backward, .left, .right]).union([.forward])
    }
}
