import SH1Assets

/// Turns the song of a map into 44.1 kHz stereo sound, independent of any audio device.
///
/// The host asks for samples at its own pace and sets the ``MusicMix`` in between.
package struct SongPlayer: Sendable {
    package static let sampleRate = 44_100
    /// The CPU clock runs 768 times for each output sample.
    private static let cyclesPerSample = 768
    /// `smf_timer_set` counts 7328 units of eight cycles, for 577.7 interrupts a second.
    private static let cyclesPerInterrupt = 7328 * 8

    private var sequencer: MusicSequencer
    private var voices = [SoundVoice](repeating: SoundVoice(), count: MusicSequencer.voiceCount)
    private var reverb: RoomReverb
    /// Cycles since the next interrupt was due.
    private var clock = 0

    package init(_ music: MapMusic) {
        sequencer = MusicSequencer(music)
        reverb = RoomReverb(depth: music.reverbDepth)
    }

    /// The first mix starts the song.
    package mutating func apply(_ mix: MusicMix) {
        for (layer, volume) in mix.layers.enumerated().dropFirst() {
            sequencer.setLayer(layer, volume: volume, on: &voices)
        }
        sequencer.setVolume(mix.sequence)
        sequencer.start()
    }

    /// The next sample, with 16-bit full scale at ±32767.
    package mutating func next() -> (left: Int, right: Int) {
        if clock >= 0 {
            sequencer.interrupt(&voices)
            clock -= Self.cyclesPerInterrupt
        }
        clock += Self.cyclesPerSample

        var left = 0, right = 0
        var reverbLeft = 0, reverbRight = 0
        for index in voices.indices {
            let sample = voices[index].next()
            left += sample.left
            right += sample.right
            guard voices[index].hasReverb else { continue }

            reverbLeft += sample.left
            reverbRight += sample.right
        }

        let wet = reverb.next(left: reverbLeft, right: reverbRight)
        return (Int(Int16(clamping: left + wet.left)), Int(Int16(clamping: right + wet.right)))
    }
}
