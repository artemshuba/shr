import Foundation
import SHCore

/// Movement around a locked enemy. Harry keeps facing it, so a direction becomes a step
/// forward, back or to the side.
struct LockedSteps: Sendable {
    private static let sideSteps: Set<Control> = [.stepLeft, .stepRight]

    let controls: Set<Control>
    let stick: PlayerStick

    /// `heading` is the camera-relative direction, or nil when directions belong to Harry.
    init(_ controls: Set<Control>, stick: PlayerStick, heading: MoveHeading?, facing: Float) {
        let other = controls.subtracting([.forward, .backward, .left, .right])
        guard let angle = Self.angle(controls, stick: stick, heading: heading, facing: facing) else {
            self.controls = other
            self.stick = .neutral
            return
        }

        let pace = heading?.stick ?? (stick.isEngaged ? .forward(strength: stick.strength.y) : .neutral)
        switch abs(angle) {
        case ...(.pi / 4):
            self.controls = other.union([.forward])
            self.stick = pace
        case (3 * .pi / 4)...:
            self.controls = other.union([.backward])
            self.stick = pace.reversed
        default:
            // The shoulder buttons already chose a side.
            let step: Control = angle > 0 ? .stepRight : .stepLeft
            self.controls = other.isDisjoint(with: Self.sideSteps) ? other.union([step]) : other
            self.stick = .neutral
        }
    }

    /// Clockwise from Harry's facing.
    private static func angle(
        _ controls: Set<Control>, stick: PlayerStick, heading: MoveHeading?, facing: Float
    ) -> Float? {
        if let heading { return (heading.yaw - facing).wrapped }
        if stick.isEngaged { return atan2(stick.tilt.x, stick.tilt.y) }

        let keys = SIMD2(controls.axis(.right, .left), controls.axis(.forward, .backward))
        return keys == .zero ? nil : atan2(keys.x, keys.y)
    }
}
