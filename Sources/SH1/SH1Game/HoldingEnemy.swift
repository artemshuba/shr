/// An enemy that can hold Harry, on the ground or by the legs.
protocol HoldingEnemy: CombatEnemy {
    /// What Harry reads under the enemy before its update.
    func captor(of harry: PlayerPin.Placement) -> PlayerPin.Captor

    mutating func stop()
}
