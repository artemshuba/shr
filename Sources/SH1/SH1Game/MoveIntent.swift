import Foundation
import SHCore
import simd

/// A direction on screen, before the camera turns it into a heading.
struct MoveIntent: Equatable, Sendable {
    private static let deadZone: Float = 0.25

    /// Clockwise from the top of the screen, in radians.
    let angle: Float
    /// Straight forward for Harry. The tilt still sets his speed.
    let stick: PlayerStick

    /// A tilted stick replaces the keys. Returns nil when nothing asks to move.
    init?(_ controls: Set<Control>, stick: PlayerStick) {
        let tilt = stick.tilt.pastDeadZone(Self.deadZone)
        if tilt != .zero {
            angle = atan2(tilt.x, tilt.y)
            self.stick = .forward(strength: simd_length(tilt))
            return
        }

        let keys = SIMD2(controls.axis(.right, .left), controls.axis(.forward, .backward))
        guard keys != .zero else { return nil }

        angle = atan2(keys.x, keys.y)
        self.stick = .neutral
    }
}
