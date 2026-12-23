/// An enemy that can keep Harry pinned to the ground.
protocol HoldingEnemy: CombatEnemy {
    /// What Harry reads under the enemy before its update.
    func captor(of harry: PlayerPin.Placement) -> PlayerPin.Captor

    mutating func stop()
}
