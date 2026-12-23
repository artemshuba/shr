/// The displacement half of Chara_MovementUpdate1.
enum EnemyStride {
    /// Native X/Z offset for a Q12 speed held over one step.
    static func offset(speed: Int, delta: Int, along heading: Int) -> SIMD2<Int> {
        let distance = (speed * delta) >> 12
        // Reduce both factors for large steps and restore their scale after
        // multiplying. Moving the shift changes rounding for negative deltas.
        let shift = abs(distance) > 32767 ? 2 : 0
        func component(_ angle: Int) -> Int {
            let v = CombatAngles.sine(angle) >> shift
            return (((distance >> shift) * v) >> 12) << (shift * 2)
        }
        return SIMD2(component(heading), component(heading + 1024))
    }
}
