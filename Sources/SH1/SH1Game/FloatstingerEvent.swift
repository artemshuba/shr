import SH1Assets

/// What an update of the moth asks for.
enum FloatstingerEvent: Equatable, Sendable {
    /// A sound at a point, native Q12.
    case play(CombatCue, at: SIMD3<Int>, volume: Int)
    /// Throws acid from one point at another, native Q12.
    case spit(from: SIMD3<Int>, to: SIMD3<Int>)
}
