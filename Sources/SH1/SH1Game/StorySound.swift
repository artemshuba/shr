import SH1Assets

/// A sound effect of the story, mixed for the listener.
package struct StorySound: Sendable {
    package let cue: StorySounds.Cue
    package let mix: CombatMix
}
