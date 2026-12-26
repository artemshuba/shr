import SH1Assets

/// What an update of the Incubus asks for.
enum IncubusEvent: Equatable, Sendable {
    case lightning(Lightning.Event)
    /// A sound of its body. Native Q12.
    case play(CombatCue, at: SIMD3<Int>, volume: Int)
}
