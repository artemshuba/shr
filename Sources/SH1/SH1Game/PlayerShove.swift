/// How the body of a boss pushes Harry about, sharedFunc_800D2E8C and Player_PositionUpdate. Native X and Z in Q12.
struct PlayerShove: Sendable {
    /// What a push does to him. The state begins with his next update.
    enum Blow: Equatable, Sendable {
        /// A knock, with its direction from the way that he faces.
        case knock(turn: Int)
        /// He staggers backward, or forward when it comes from behind.
        case stagger(forward: Bool)
        case death
        /// The Split Head closes its jaws on him.
        case swallowed
    }

    /// What one hit of the body adds, from how hard it was.
    struct Impact: Equatable, Sendable {
        let damage: Int
        /// It is hard enough to move him out of his stance.
        let knocks: Bool
        /// It is no more than a knock, which has a cry of its own.
        let isLight: Bool

        /// - Parameter force: The squares of the depth on both axes.
        init(_ force: SIMD2<Int>) {
            let square = force.x * force.x + force.y * force.y
            let size = PlayerShove.size(force)
            knocks = square > 3072
            isLight = square <= 7168
            damage = isLight ? size * 64 : size * 4
        }
    }

    /// The sum of the hits that makes him stagger.
    private static let staggerLimit = 7168
    /// What he turns by on a frame of the original, which is 5.6 degrees.
    private static let turnStep = 64
    /// Q12_ANGLE(174.4)
    private static let almostBack = 1984

    /// How far the body wants him to go on his next move.
    var offset = SIMD2<Int>.zero
    /// What a wall has left of that, turned against the body.
    var recoil = SIMD2<Int>.zero
    /// What waits for his next update.
    var blow: Blow?
    /// PlayerFlag_DamageReceived. He has cried out over this contact.
    var hasCried = false
    /// D_800D587C, the sum of the hits since the body last let go of him.
    private var total = 0
    /// field_118, the way of the last hit.
    private var heading = 0

    /// Adds a hit. Without any force the count starts again.
    mutating func press(_ force: SIMD2<Int>) {
        if force == .zero { total = 0 } else { heading = CombatAngles.angle(force.x, force.y) & 4095 }
    }

    /// The blow of a hit that is hard enough, for Harry who looks along `yaw`.
    mutating func strike(_ force: SIMD2<Int>, yaw: Int) -> Blow? {
        total += Self.size(force)
        guard Impact(force).knocks else { return nil }

        let turn = (heading - yaw) & 4095
        return total > Self.staggerLimit ? .stagger(forward: (1024..<3072).contains(turn)) : .knock(turn: turn)
    }

    /// The yaw of a staggering Harry on the next frame of the original. He turns his front or his back to the push.
    func turned(_ yaw: Int, forward: Bool) -> Int {
        let turn = GroanerMovement.signed(heading - yaw)
        if forward {
            guard abs(turn) >= 1024 else { return yaw }

            return abs(turn) >= Self.almostBack ? heading + 2048 : yaw - turn.signum() * Self.turnStep
        }
        guard abs(turn) < 1024 else { return yaw }

        return abs(turn) < Self.turnStep ? heading : yaw + turn.signum() * Self.turnStep
    }

    private static func size(_ force: SIMD2<Int>) -> Int {
        Int(Double(force.x * force.x + force.y * force.y).squareRoot())
    }
}
