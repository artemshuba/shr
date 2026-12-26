/// How Harry moves on while an injury has his whole body.
enum InjuryMomentum: Equatable, Sendable {
    case none
    /// A hit on the head. He keeps his way.
    case stumble
    /// Player_FallBackward. He flies backward.
    case fall
    /// He falls from an edge, on in the way that he has gone.
    case edge(PlayerFall)
    /// He jumps back and lands on nothing.
    case missedJump
    /// The bite of a Bloodsucker throws him. The angle, of 4096 to a turn, is from where he looks to where he flies.
    case push(turn: Int)
    /// Nobody comes close to the Incubator. The angle is as for a push.
    case repulse(turn: Int)
    /// A shot of Cybil's throws him down. The angle is as for a push.
    case knockdown(turn: Int)

    /// Metres a second. The push is 6553 in Q12.
    private static let fallSpeed: Float = 2.3, pushSpeed: Float = 6553.0 / 4096, repulseSpeed: Float = 4
    private static let knockdownSpeed: Float = 1.5, missedJumpSpeed: Float = 1.25
    /// What a step of 1/30 s takes from the speed, Q12: 0.4 m/s, and 0.5 m/s for a push or a shot.
    private static let friction = 1638, pushFriction = 2048
    /// TIMESTEP_30_FPS
    private static let frame = 136

    /// What an update of Q12 seconds takes from the speed of a shove that lightning has turned into a slide, Q12.
    static func slideDrag(_ delta: Int) -> Int { (pushFriction * delta) / frame }

    func speed(from current: Float) -> Float {
        switch self {
        case .none: 0
        case .stumble, .edge: current
        case .fall: Self.fallSpeed
        case .missedJump: Self.missedJumpSpeed
        case .push: Self.pushSpeed
        case .repulse: Self.repulseSpeed
        case .knockdown: Self.knockdownSpeed
        }
    }

    /// Radians from where he looks to where he goes.
    func heading(from current: Float) -> Float {
        switch self {
        case .none: 0
        case .stumble, .edge: current
        case .fall, .missedJump: .pi
        case .push(let turn), .repulse(let turn), .knockdown(let turn): Float(turn) * .pi / 2048
        }
    }

    /// What an update of Q12 seconds takes from the speed, Q12.
    ///
    /// Player_LogicUpdate 1454–1462, 1995–2004 and 2478–2485: a half, a quarter or an eighth of what a step of 1/30 s has in the original.
    func drag(_ delta: Int) -> Int {
        switch self {
        case .none, .stumble, .edge(.forward): ((Self.friction * delta) / Self.frame) >> 1
        case .fall, .missedJump, .edge(.backward): ((Self.friction * delta) / Self.frame) >> 2
        case .push, .repulse: ((Self.pushFriction * delta) / Self.frame) >> 2
        case .knockdown: ((Self.pushFriction * delta) / Self.frame) >> 3
        }
    }
}
