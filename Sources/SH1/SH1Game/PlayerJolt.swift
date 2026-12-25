import SH1Assets

/// The jerk of Harry by a blow that shoves him, Player_LogicUpdate 2487–2494 and Player_PositionUpdate 6860–6900.
///
/// The original takes the plain sum of the squared shove for a speed, and keeps only 16 bits of its parts along X and Z.
/// What is left of them says little about the blow: for one frame he jumps up to 0.45 m, or does not move at all.
enum PlayerJolt {
    /// A PAL frame, Q12 seconds.
    private static let frame = 163

    /// - Parameter push: How hard the blow shoves him, native Q12.
    /// - Returns: How far he goes on level ground, native X and Z in Q12.
    static func offset(_ push: SIMD3<Int>, angle: AngleTable) -> SIMD2<Int> {
        guard push != .zero else { return .zero }

        let shove = SIMD3<Int32>(truncatingIfNeeded: push), squares = shove &* shove
        let speed = squares.x &+ squares.y &+ squares.z
        // The lowest bit of the angle decides which bits of the speed are left.
        let heading = angle(push.x, push.z)
        let x = part(of: speed, CombatAngles.sine(heading)), z = part(of: speed, CombatAngles.sine(heading + 1024))
        let distance = CombatRoot.whole(x * x + z * z)
        return EnemyStride.offset(speed: speed < 0 ? -distance : distance, delta: frame, along: heading)
    }

    private static func part(of speed: Int32, _ share: Int) -> Int {
        Int(Int16(truncatingIfNeeded: (speed &* Int32(share)) >> 12))
    }
}
