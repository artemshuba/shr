import SH1Assets

/// What the Split Head asks to hear or to spill while its control runs.
enum SplitHeadCry: Equatable, Sendable {
    /// At its own place, in full volume.
    case cue(CombatCue)
    /// The lasting roar. The volume is Q7.
    case roar(volume: Int)
    /// The end of the roar.
    case hush
    /// A bite into Harry, who is in the jaws already.
    case chew
}
