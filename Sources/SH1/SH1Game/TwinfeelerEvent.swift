import SH1Assets

/// What an update of the larva asks for.
enum TwinfeelerEvent: Equatable, Sendable {
    /// A sound at its place.
    case play(CombatCue)
    case stop(CombatCue)
    /// Throws acid from its head at a point, native Q12.
    case spit(from: SIMD3<Int>, to: SIMD3<Int>)
}
