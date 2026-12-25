import SH1Assets

/// Turns the songs and the effects of a map into 44.1 kHz stereo sound, independent of any audio device.
///
/// Both share 24 voices and one reverb, as on the PlayStation. The host asks for samples at
/// its own pace. In between it sets the ``MusicMix`` and starts effects.
package struct SoundChip: Sendable {
    package static let sampleRate = 44_100
    /// The CPU clock runs 768 times for each output sample.
    private static let cyclesPerSample = 768
    /// `smf_timer_set` counts 7328 units of eight cycles, for 577.7 interrupts a second.
    private static let cyclesPerInterrupt = 7328 * 8

    private var songs: [MapMusic]
    /// The place of the song that is loaded.
    private var song = 0
    private var isSounding = false
    private var sequencer: MusicSequencer
    private var voices = [SoundVoice](repeating: SoundVoice(), count: MusicSequencer.voiceCount)
    private var reverb: RoomReverb
    /// Cycles since the next interrupt was due.
    private var clock = 0

    package init(_ music: MapMusic) { self.init([music]) }

    /// - Parameter songs: Those of one map, all with the same reverb. There is at least one.
    package init(_ songs: [MapMusic]) {
        self.songs = songs
        sequencer = MusicSequencer(songs[0])
        reverb = RoomReverb(depth: songs[0].reverbDepth)
    }

    /// The sound of the next map. Its song is the one that sounds now, and plays on. The effects fade out.
    ///
    /// - Parameters:
    ///   - songs: Those of the next map.
    ///   - mix: What the next map begins with.
    /// - Returns: Nil if another song or none is on.
    package func continued(with songs: [MapMusic], mix: MusicMix?) -> SoundChip? {
        guard isSounding, let mix, songs.indices.contains(mix.song), songs[mix.song].number == self.songs[song].number
        else { return nil }

        var next = self
        next.songs = songs
        next.song = mix.song
        next.sequencer.releaseEffects(on: &next.voices)
        next.reverb.setDepth(songs[mix.song].reverbDepth)
        return next
    }

    /// The first mix of a song starts it from the beginning, and nil ends it.
    package mutating func apply(_ mix: MusicMix?) {
        guard let mix else {
            if isSounding { sequencer.load(songs[song], on: &voices) }
            isSounding = false
            return
        }

        if mix.song != song {
            song = mix.song
            sequencer.load(songs[song], on: &voices)
        }
        isSounding = true
        for (layer, volume) in mix.layers.enumerated().dropFirst() {
            sequencer.setLayer(layer, volume: volume, on: &voices)
        }
        sequencer.setVolume(mix.sequence)
        sequencer.start()
    }

    /// Starts an effect and returns its voice, or nil when all of them are busy.
    /// - Parameters:
    ///   - id: Names the effect for ``release(_:)`` and ``update(_:left:right:pitchChange:)``.
    ///   - left: Up to 127, as `right`.
    ///   - fine: A change of the pitch in 1/128 semitones.
    @discardableResult
    package mutating func play(
        _ effect: SoundEffect, id: Int? = nil, left: Int, right: Int, fine: Int = 0
    ) -> Int? {
        sequencer.play(effect, id: id, left: left, right: right, fine: fine, on: &voices)
    }

    /// `Sd_SfxStop`. The envelope fades the effect out.
    package mutating func release(_ id: Int) {
        sequencer.release(id, on: &voices)
    }

    /// `Sd_SfxAttributesUpdate`, which leaves out the volumes of the bank.
    /// - Parameters:
    ///   - left: Up to 127, as `right`.
    ///   - pitchChange: Added to the pitch at the start, in units of 1/4096 of 44.1 kHz.
    package mutating func update(_ id: Int, left: Int, right: Int, pitchChange: Int = 0) {
        sequencer.update(id, left: left << 7, right: right << 7, pitchChange: pitchChange, on: &voices)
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
