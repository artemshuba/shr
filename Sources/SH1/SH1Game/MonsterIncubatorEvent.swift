import SH1Assets

/// What an update of the Incubator asks for.
enum MonsterIncubatorEvent: Equatable, Sendable {
    /// Native Q12.
    case play(CombatCue, at: SIMD3<Int>, volume: Int)
    /// Harry is too close. The way that he flies, 4096 units a turn.
    case push(heading: Int)
    /// Lightning has hit him. Q12
    case shock(damage: Int)
}
