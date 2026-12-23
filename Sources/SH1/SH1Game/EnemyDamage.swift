/// The sum of one attack's contacts with an enemy.
struct EnemyDamage {
    let amountQ12: Int
    let attack: Int
    /// The attacker's yaw in radians.
    let heading: Float
    let impulse: SIMD3<Float>
}
