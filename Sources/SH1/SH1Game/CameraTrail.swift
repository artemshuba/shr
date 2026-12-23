import SHCore

/// The facing that the road camera sees. The original camera swings behind Harry as fast as
/// he turns, which keeps him still on screen. A slower swing shows him run to the side.
struct CameraTrail: Sendable {
    enum Pace {
        /// As the original does.
        case immediate
        /// Harry has turned to an enemy, or the player looks ahead.
        case brisk
        case slow

        /// Radians per second.
        fileprivate var rate: Float? {
            switch self {
            case .immediate: nil
            case .brisk: 2 * .pi
            case .slow: 40 * .pi / 180
            }
        }
    }

    private var yaw: Float?

    mutating func follow(_ subject: CameraSubject, pace: Pace, seconds dt: Float) -> CameraSubject {
        guard let rate = pace.rate, let yaw, dt > 0 else {
            yaw = subject.yaw
            return subject
        }

        let step = (subject.yaw - yaw).wrapped.clamped(-rate * dt...rate * dt)
        self.yaw = yaw + step
        return subject.seen(facing: yaw + step, turnRate: step / dt)
    }
}
