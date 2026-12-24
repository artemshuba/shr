/// One command of a music track and the time that passes before it.
package struct MusicEvent: Sendable, Equatable {
    /// How a channel sends its notes to the reverb.
    package enum Reverb: Sendable {
        /// Each tone decides with ``SoundTone/hasReverb``.
        case byTone
        case off
        case on
    }

    package enum Action: Sendable, Equatable {
        case noteOn(note: Int, velocity: Int)
        case noteOff(note: Int)
        case channel(Int)
        case program(Int)
        case pitchBend(Int)
        /// Applies the bend to notes that already sound. They would follow it a moment later anyway.
        case refreshPitch
        case volume(Int)
        case pan(Int)
        case expression(Int)
        /// Turns the right side upside down, which spreads the sound beyond the speakers.
        case wide(Bool)
        case reverb(Reverb)
        /// The tempo of every track, in 1/256 of a step per timer interrupt.
        case tempo(Int)
        case loopStart
        case loopEnd
    }

    /// Sequencer steps since the previous event. Events of the same step have 0.
    package let wait: Int
    package let action: Action

    package init(wait: Int, action: Action) {
        self.wait = wait
        self.action = action
    }
}
