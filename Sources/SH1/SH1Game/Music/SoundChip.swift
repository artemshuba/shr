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
    /// `SdSetMVol`, up to ``MasterVolume/full``.
    var master = MasterVolume.full
    /// Cycles since the next interrupt was due.
    private var clock = 0

    package init(_ music: MapMusic) { self.init([music]) }

    /// - Parameter songs: Those of one map, all with the same reverb. There is at least one.
    package init(_ songs: [MapMusic]) {
        self.songs = songs
        sequencer = MusicSequencer(songs[0])
        sequencer.reserveTracks(songs.map(\.score.tracks.count).max() ?? 0)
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
        next.sequencer.reserveTracks(songs.map(\.score.tracks.count).max() ?? 0)
        next.sequencer.releaseEffects(on: &next.voices)
        // The next map gives out its slots anew. What still fades must not sound from one of them.
        for index in next.voices.indices { next.voices[index].placement = nil }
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

    /// `SdSetMono` and `SdSetStereo`.
    package mutating func setMono(_ isMono: Bool) { sequencer.isMono = isMono }

    /// Starts an effect and returns its voice, or nil when all of them are busy.
    /// - Parameters:
    ///   - id: Names the effect for ``release(_:)`` and ``update(_:left:right:pitchChange:)``.
    ///   - left: Up to 127, as `right`.
    ///   - fine: A change of the pitch in 1/128 semitones.
    ///   - slot: Where ``next(placing:)`` hands over the sound. Nil leaves it to the sides.
    @discardableResult
    package mutating func play(
        _ effect: SoundEffect, id: Int? = nil, left: Int, right: Int, fine: Int = 0, slot: Int? = nil
    ) -> Int? {
        sequencer.play(effect, id: id, left: left, right: right, fine: fine, slot: slot, on: &voices)
    }

    /// `Sd_SfxStop`. The envelope fades the effect out.
    package mutating func release(_ id: Int) {
        sequencer.release(id, on: &voices)
    }

    /// `Sd_SfxAttributesUpdate`, which leaves out the volumes of the bank.
    /// - Parameters:
    ///   - left: Up to 127, as `right`.
    ///   - pitchChange: Added to the pitch at the start, in units of 1/4096 of 44.1 kHz.
    ///   - slot: As for ``play(_:id:left:right:fine:slot:)``.
    package mutating func update(_ id: Int, left: Int, right: Int, pitchChange: Int = 0, slot: Int? = nil) {
        sequencer.update(
            id, left: left << 7, right: right << 7, pitchChange: pitchChange, slot: slot, on: &voices)
    }

    /// The slots that sound right now, one bit each.
    package var soundingSlots: UInt32 {
        voices.reduce(0) { slots, voice in
            guard voice.isSounding, let placement = voice.placement else { return slots }
            return slots | 1 << UInt32(placement.slot)
        }
    }

    /// The next sample, with 16-bit full scale at ±32767. Every sound is in it, as on the PlayStation.
    package mutating func next() -> (left: Int, right: Int) {
        mix { _, _ in false }
    }

    /// The next sample without the sounds that have a slot. Their part of the reverb stays in it.
    /// - Parameter place: Gets the slot and the sample of each of these sounds, in the scale of the result.
    package mutating func next(placing place: (_ slot: Int, _ sample: Int) -> Void) -> (left: Int, right: Int) {
        let master = master
        return mix { placement, value in
            place(placement.slot, Self.mastered((value * placement.level) >> 14, by: master))
            return true
        }
    }

    /// - Parameter place: Returns whether it took the sound out of the sides.
    private mutating func mix(
        placing place: (SoundVoice.Placement, _ value: Int) -> Bool
    ) -> (left: Int, right: Int) {
        if clock >= 0 {
            sequencer.interrupt(&voices)
            clock -= Self.cyclesPerInterrupt
        }
        clock += Self.cyclesPerSample

        var left = 0, right = 0
        var reverbLeft = 0, reverbRight = 0
        for index in voices.indices {
            let value = voices[index].next()
            let sample = (left: (value * voices[index].left) >> 14, right: (value * voices[index].right) >> 14)
            if voices[index].hasReverb {
                reverbLeft += sample.left
                reverbRight += sample.right
            }
            if let placement = voices[index].placement, place(placement, value) { continue }

            left += sample.left
            right += sample.right
        }

        let wet = reverb.next(left: reverbLeft, right: reverbRight)
        return (
            Self.mastered(Int(Int16(clamping: left + wet.left)), by: master),
            Self.mastered(Int(Int16(clamping: right + wet.right)), by: master)
        )
    }

    private static func mastered(_ sample: Int, by level: Int) -> Int {
        level == MasterVolume.full ? sample : sample * level / MasterVolume.full
    }
}
