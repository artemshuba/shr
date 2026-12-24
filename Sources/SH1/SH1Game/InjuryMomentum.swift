/// How Harry moves on while an injury has his whole body.
enum InjuryMomentum: Sendable {
    case none
    /// A hit on the head. He keeps his way.
    case stumble
    /// Player_FallBackward. He flies backward.
    case fall

    /// Metres a second.
    private static let fallSpeed: Float = 2.3

    func speed(from current: Float) -> Float {
        switch self {
        case .none: 0
        case .stumble: current
        case .fall: Self.fallSpeed
        }
    }

    /// Radians from where he looks to where he goes.
    func heading(from current: Float) -> Float {
        switch self {
        case .none: 0
        case .stumble: current
        case .fall: .pi
        }
    }

    /// What an update of Q12 seconds takes from the speed, Q12.
    ///
    /// Player_LogicUpdate 1995–2004: a half or a quarter of the 0.4 m/s that a step of 1/30 s has in the original.
    func drag(_ delta: Int) -> Int {
        let step = (1638 * delta) / 136
        return self == .fall ? step >> 2 : step >> 1
    }
}
