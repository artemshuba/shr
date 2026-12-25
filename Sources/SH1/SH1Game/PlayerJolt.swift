import SH1Assets

/// The jerk of Harry by a blow that shoves him, Player_LogicUpdate 1401–1416 and 2478–2494 and Player_PositionUpdate
/// 6860–6900.
///
/// The original takes the plain sum of the squared shove for a speed, and keeps only 16 bits of it. What is left says
/// little about the blow: for one frame he jumps up to 0.3 m either way, or does not move at all.
struct PlayerJolt: Equatable, Sendable {
    static let none = Self()

    /// A PAL frame, Q12 seconds.
    private static let frame = 163

    /// How hard the blow shoves him, native Q12.
    var push = SIMD3<Int>.zero
    /// What the frames since the blow have taken from the speed, Q12.
    var loss = 0

    /// What is left of the sum, Q12.
    var speed: Int16 {
        let shove = SIMD3<Int32>(truncatingIfNeeded: push), squares = shove &* shove
        let sum = Int16(truncatingIfNeeded: squares.x &+ squares.y &+ squares.z)
        return loss > 0 ? Int16(max(0, Int(sum) - loss)) : sum
    }

    /// How far he goes on level ground, native X and Z in Q12.
    func offset(angle: AngleTable) -> SIMD2<Int> {
        guard push != .zero else { return .zero }

        let speed = speed, heading = angle(push.x, push.z)
        let x = Self.part(of: speed, CombatAngles.sine(heading))
        let z = Self.part(of: speed, CombatAngles.sine(heading + 1024))
        let distance = CombatRoot.whole(x * x + z * z)
        return EnemyStride.offset(speed: speed < 0 ? -distance : distance, delta: Self.frame, along: heading)
    }

    private static func part(of speed: Int16, _ share: Int) -> Int {
        (Int(speed) * share) >> 12
    }
}
