import SHCore

/// Camera-relative movement for one step: where Harry should go, and the original controls that walk there.
struct MoveHeading: Sendable {
    let yaw: Float
    /// The tilt as if he walked forward.
    let stick: PlayerStick
    /// Whether he walks there backward.
    var backsUp = false

    /// Where his body should point.
    var facing: Float { backsUp ? (yaw + .pi).wrapped : yaw }
    /// The tilt that ``controls(from:)`` goes with.
    var legStick: PlayerStick { backsUp ? stick.reversed : stick }

    /// Sidesteps and the look ahead stay with Harry.
    func controls(from controls: Set<Control>) -> Set<Control> {
        controls.subtracting([.forward, .backward, .left, .right]).union([backsUp ? .backward : .forward])
    }
}
