import SH1Assets

/// A sound effect of the story, mixed for the listener.
package struct StorySound: Sendable {
    package enum Order: Sendable, Equatable {
        case plays
        /// Changes the sound that is on, if it is.
        case changes
        case stops
    }

    package let cue: StorySounds.Cue
    package let mix: CombatMix
    package var order = Order.plays
}
