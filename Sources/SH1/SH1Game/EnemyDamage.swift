/// The sum of one attack's contacts with an enemy.
struct EnemyDamage {
    let amountQ12: Int
    let attack: Int
    /// The attacker's yaw in radians.
    let heading: Float
    let impulse: SIMD3<Float>

    /// Both as one blow, from where the later one came.
    func adding(_ other: Self) -> Self {
        Self(
            amountQ12: amountQ12 + other.amountQ12, attack: other.attack, heading: other.heading,
            impulse: impulse + other.impulse)
    }
}
