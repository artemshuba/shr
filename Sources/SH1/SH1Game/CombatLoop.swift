import SH1Assets

/// A sound that goes on until its enemy stops it.
package struct CombatLoop: Sendable, Equatable {
    package let cue: CombatCue
    /// The last volumes that the enemy asked for.
    package internal(set) var mix: CombatMix
    /// Added to the pitch at the start, in units of 1/4096 of 44.1 kHz.
    package internal(set) var pitchChange = 0
}
