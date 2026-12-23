/// The target of an armed Harry and how his torso follows it.
struct WeaponAim: Sendable {
    /// Horizontal, measured from the downward axis. One turn is 4096.
    private static let level = 1024

    /// The slot of the locked enemy.
    var target: Int?
    /// The enemy that a modern lock follows, or nil while the original rules apply.
    var focus: TargetFocus?
    var pitch = level
    /// player field_104, Q12 seconds on the current target.
    var time = 0
    var flex = PlayerFlex()
    /// Where the last attack started. The next lock search reads it before
    /// the bones move.
    var origin: SIMD3<Float>?
    private var playerPosition: SIMD3<Float>?
    private var enemyPosition: SIMD3<Float>?

    func hasMoved(player: SIMD3<Float>, enemy: SIMD3<Float>) -> Bool {
        playerPosition != player || enemyPosition != enemy
    }

    mutating func remember(player: SIMD3<Float>, enemy: SIMD3<Float>?) {
        playerPosition = player
        enemyPosition = enemy
    }

    mutating func take(_ lock: AimLock?) {
        target = lock?.index
        levelPitch(lock)
    }

    mutating func levelPitch(_ lock: AimLock?) {
        pitch = lock?.pitch ?? Self.level
    }
}
