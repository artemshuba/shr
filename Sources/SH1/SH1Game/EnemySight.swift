/// func_8006FD90, the cone in which an enemy sees Harry. The farther he
/// stands from its nose, the closer he can come unseen.
struct EnemySight {
    /// Q12 distance that counts even right behind the enemy.
    let base: Int
    /// Q12 distance added straight ahead.
    let reach: Int
    /// How sharply the cone narrows away from the nose. One is linear.
    let power: Int

    func covers(_ player: EnemyBearing) -> Bool { covers(distance: player.distance, turn: player.turn) }

    /// `turn` is the signed angle from the enemy's nose to Harry.
    func covers(distance: Int, turn: Int) -> Bool {
        let ahead = 4096 - 2 * abs(turn)
        let weight = (1..<power).reduce(ahead) { weight, _ in (weight * ahead) >> 12 }
        return distance <= base + ((reach * weight) >> 12)
    }
}
