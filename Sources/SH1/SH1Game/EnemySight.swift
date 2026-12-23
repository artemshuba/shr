/// func_8006FD90, the cone in which an enemy sees Harry. The farther he
/// stands from its nose, the closer he can come unseen.
struct EnemySight {
    /// Q12 distance that counts even right behind the enemy.
    let base: Int
    /// Q12 distance added straight ahead.
    let reach: Int
    /// Narrows the cone quadratically instead of linearly.
    let squared: Bool

    func covers(_ player: EnemyBearing) -> Bool {
        let turn = 4096 - 2 * abs(player.turn)
        let weight = squared ? (turn * turn) >> 12 : turn
        return player.distance <= base + ((reach * weight) >> 12)
    }
}
