/// How Harry moves while a hit has him.
enum InjuryTravel: Equatable, Sendable {
    case still
    /// A hit on the head. He goes on the way he went and slows down.
    case coasting
    /// A Bloodsucker throws him. The angle is from the way he faces to the way he flies.
    case pushed(turn: Int)

    /// PLAYER_PROPS.moveSpeed after the bite of a Bloodsucker, Q12 1.6 m/s.
    static let pushSpeed = 6553
    /// TIMESTEP_30_FPS
    private static let frame = 136

    /// What one update takes off the speed. Both terms belong to Player_LogicUpdate.
    func drag(delta: Int) -> Int {
        switch self {
        case .still: 0
        case .coasting: ((1638 * delta) / Self.frame) >> 1
        case .pushed: ((2048 * delta) / Self.frame) >> 2
        }
    }
}
