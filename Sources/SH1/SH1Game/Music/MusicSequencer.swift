import SH1Assets

/// Plays a score on 24 voices, one timer interrupt at a time.
///
/// EUR libsd/smf_mid.c `midi_smf_main`, smf_io.c `key_on`, `key_off`, `control_change` and
/// `midi_vsync`, smf_snd.c `SdAutoKeyOffCheck` and smf_main.c `smf_timer`. Vibrato, tremolo,
/// portamento, pedals and monophonic channels are absent, as none of the 40 scores uses them.
/// ``MusicScore`` refuses their controllers. The sound effects take their voices here as well,
/// through smf_snd.c `SdUtKeyOn`, so a crowded moment can silence either.
struct MusicSequencer: Sendable {
    private enum LoopRequest {
        case mark
        case jump
    }

    static let voiceCount = 24
    /// The volume and pitch updates run on every eleventh interrupt, about 52 times a second.
    private static let interruptsPerUpdate = 11
    private static let midiChannels = 16
    /// Channel 0x20 of the original marks an effect, which no controller of the song reaches.
    private static let effectChannel = 0x20

    /// `sd_mono_st_flag`. A note that sounds keeps its sides until its volume changes.
    var isMono = false
    private var music: MapMusic
    /// Set by ``setVolume(_:)`` and applied to sounding notes at the next update.
    private var volume = 0
    private var volumeChanged = false
    private var isPlaying = false
    private var tracks: [MusicTrackCursor]
    private var channels = [MusicChannel](repeating: MusicChannel(), count: midiChannels)
    private var notes = [MusicVoice](repeating: MusicVoice(), count: voiceCount)
    private var interrupts = 0

    init(_ music: MapMusic) {
        self.music = music
        tracks = music.score.tracks.map(MusicTrackCursor.init)
    }

    /// Makes room for the longest list of tracks, so that ``load(_:on:)`` never allocates on the audio thread.
    mutating func reserveTracks(_ count: Int) {
        tracks.reserveCapacity(count)
    }

    /// `SdSeqPlay` from the beginning.
    mutating func start() {
        isPlaying = true
    }

    /// `SdSeqStop`. Its notes are released, and the effects play on.
    mutating func stop(on voices: inout [SoundVoice]) {
        guard isPlaying else { return }

        isPlaying = false
        for index in notes.indices where notes[index].channel != Self.effectChannel && notes[index].state != .free {
            voices[index].keyOff()
            notes[index].state = .free
        }
    }

    /// Puts another song in place of this one. It waits for ``start()``.
    mutating func load(_ next: MapMusic, on voices: inout [SoundVoice]) {
        stop(on: &voices)
        music = next
        tracks.removeAll(keepingCapacity: true)
        for events in next.score.tracks { tracks.append(MusicTrackCursor(events)) }
        for index in channels.indices { channels[index] = MusicChannel() }
        // The next update must not take the notes of the last song for those of this one.
        for index in notes.indices where notes[index].channel != Self.effectChannel { notes[index] = MusicVoice() }
    }

    /// `SdSeqSetVol`, 0...127.
    mutating func setVolume(_ level: Int) {
        guard level != volume else { return }

        volume = level
        volumeChanged = true
    }

    /// `Sd_MidiChannelsVolumeSet`. Released notes keep their volume.
    mutating func setLayer(_ layer: Int, volume: Int, on voices: inout [SoundVoice]) {
        for (channel, owner) in music.channelLayers.enumerated() where owner == layer {
            channels[channel].volume = volume
            updateVolumes(of: channel, on: &voices)
        }
    }

    mutating func interrupt(_ voices: inout [SoundVoice]) {
        if isPlaying { playTracks(on: &voices) }
        if interrupts >= Self.interruptsPerUpdate {
            if isPlaying { update(&voices) }
            releaseEnded(&voices)
            interrupts = 0
        }
        interrupts += 1
    }

    /// `SdUtKeyOn` and `SdUtKeyOnV`. `left` and `right` go up to 127, `fine` counts 1/128 semitones.
    ///
    /// Returns the voice, or nil when the original drops the sound because every voice is busy.
    /// - Parameter slot: The place the sound is heard from, if it has one.
    mutating func play(
        _ effect: SoundEffect, id: Int?, left: Int, right: Int, fine: Int, slot: Int?, on voices: inout [SoundVoice]
    ) -> Int? {
        let tone = effect.tone, pitch = (effect.note << 7) + fine
        guard tone.notes.contains(pitch >> 7),
            let index = voices.firstIndex(where: { $0.status == .off })
                ?? notes.firstIndex(where: { $0.state == .free })
        else { return nil }

        cut(&voices[index])
        notes[index] = MusicVoice()
        notes[index].channel = Self.effectChannel
        notes[index].note = pitch >> 7
        notes[index].effect = id
        notes[index].pitch = MusicVoice.pitch(fine: pitch, tone: tone)
        notes[index].state = .playing

        voices[index].left = (effect.left * left) >> 7
        voices[index].right = (effect.right * right) >> 7
        if isMono {
            voices[index].left = (voices[index].left + voices[index].right) >> 1
            voices[index].right = voices[index].left
        }
        voices[index].placement = slot.map {
            .init(slot: $0, level: (max(effect.left, effect.right) * max(left, right)) >> 7)
        }
        voices[index].pitch = notes[index].pitch
        voices[index].hasReverb = tone.hasReverb
        voices[index].keyOn(effect.sample, attackDecay: tone.attackDecay, sustainRelease: tone.sustainRelease)
        return index
    }

    /// `SdVoKeyOff`. It stops every voice that plays the effect.
    mutating func release(_ id: Int, on voices: inout [SoundVoice]) {
        for index in notes.indices where isPlaying(id, on: index) {
            voices[index].keyOff()
            notes[index].note = 0
            notes[index].state = .free
        }
    }

    /// `Sd_AllSfxWithRRStop`. The song plays on.
    mutating func releaseEffects(on voices: inout [SoundVoice]) {
        for index in notes.indices where notes[index].channel == Self.effectChannel && notes[index].state != .free {
            voices[index].keyOff()
            notes[index].state = .free
        }
    }

    /// `Sd_SfxAttributesUpdate` with volumes in the units of ``SoundVoice``. A sound that found no voice stays silent.
    mutating func update(
        _ id: Int, left: Int, right: Int, pitchChange: Int, slot: Int?, on voices: inout [SoundVoice]
    ) {
        guard let index = notes.indices.last(where: { isPlaying(id, on: $0) }) else { return }

        voices[index].left = left
        voices[index].right = right
        voices[index].placement = slot.map { .init(slot: $0, level: max(left, right)) }
        voices[index].pitch = notes[index].pitch + pitchChange
    }

    private func isPlaying(_ id: Int, on index: Int) -> Bool {
        notes[index].channel == Self.effectChannel && notes[index].effect == id && notes[index].state != .free
    }

    // MARK: - Score

    private mutating func playTracks(on voices: inout [SoundVoice]) {
        var loop: LoopRequest?
        for index in tracks.indices {
            let events = music.score.tracks[index]
            guard tracks[index].advance(in: events) else { continue }

            repeat {
                perform(events[tracks[index].next].action, track: index, loop: &loop, on: &voices)
            } while tracks[index].proceed(in: events)
        }

        // All tracks finish the step before any of them jumps.
        switch loop {
        case .mark: for index in tracks.indices { tracks[index].markLoop() }
        case .jump: for index in tracks.indices { tracks[index].returnToLoop() }
        case nil: break
        }
    }

    private mutating func perform(
        _ action: MusicEvent.Action, track: Int, loop: inout LoopRequest?, on voices: inout [SoundVoice]
    ) {
        let channel = tracks[track].channel
        switch action {
        case .noteOn(let note, let velocity): keyOn(note, velocity: velocity, channel: channel, on: &voices)
        case .noteOff(let note): keyOff(note, channel: channel, on: &voices)
        case .channel(let number): tracks[track].channel = number
        case .program(let number): channels[channel].program = number
        case .pitchBend(let bend): channels[channel].bend = bend
        case .refreshPitch: refreshPitch(of: channel, on: &voices)
        case .volume(let level):
            channels[channel].volume = level
            updateVolumes(of: channel, on: &voices)
        case .pan(let pan):
            channels[channel].pan = pan
            updateVolumes(of: channel, on: &voices)
        case .expression(let level):
            channels[channel].expression = level
            updateVolumes(of: channel, on: &voices)
        case .wide(let isWide): channels[channel].isWide = isWide
        case .reverb(let reverb): channels[channel].reverb = reverb
        case .tempo(let tempo):
            for index in tracks.indices { tracks[index].tempo = tempo }
        case .loopStart: loop = .mark
        case .loopEnd: loop = .jump
        }
    }

    // MARK: - Notes

    private mutating func keyOn(_ note: Int, velocity: Int, channel: Int, on voices: inout [SoundVoice]) {
        // Songs 5 and 10 name programs past those of their banks. `key_on` finds no tone with a sample there.
        guard music.bank.programs.indices.contains(channels[channel].program) else { return }

        let program = music.bank.programs[channels[channel].program]
        for tone in program.tones where tone.notes.contains(note) {
            guard let index = freeVoice(channel: channel, note: note, in: voices) else { continue }

            cut(&voices[index])
            notes[index].channel = channel
            notes[index].effect = nil
            notes[index].note = note
            notes[index].velocity = velocity
            notes[index].program = program
            notes[index].tone = tone
            notes[index].state = .playing
            notes[index].bend = MusicVoice.unknownBend
            notes[index].updateVolume(channels[channel], bank: music.bank, isMono: isMono)
            voices[index].hasReverb =
                switch channels[channel].reverb {
                case .byTone: tone.hasReverb
                case .off: false
                case .on: true
                }

            // A silent note takes the voice but never starts it, so a layer that fades in
            // is heard from its next note on. What the voice played before rings out unchanged.
            let volume = chipVolume(of: index)
            guard volume.left | volume.right != 0 else { continue }

            (voices[index].left, voices[index].right) = volume
            voices[index].placement = nil
            voices[index].pitch = MusicVoice.pitch(note: note, bend: channels[channel].bend, tone: tone)
            voices[index].keyOn(
                music.bank.samples[tone.sample], attackDecay: tone.attackDecay, sustainRelease: tone.sustainRelease)
        }
    }

    private mutating func keyOff(_ note: Int, channel: Int, on voices: inout [SoundVoice]) {
        for index in notes.indices where notes[index].channel == channel && notes[index].note == note {
            // Restores the envelope that a cut may have replaced.
            if let tone = notes[index].tone {
                voices[index].setRates(attackDecay: tone.attackDecay, sustainRelease: tone.sustainRelease)
            }
            voices[index].keyOff()
            notes[index].state = .free
        }
    }

    /// `voice_check`: a silent voice, then a fading one, then the same note, then a free one.
    private func freeVoice(channel: Int, note: Int, in voices: [SoundVoice]) -> Int? {
        voices.firstIndex { $0.status == .off }
            ?? voices.firstIndex { $0.status == .releasing }
            ?? notes.firstIndex { $0.channel == channel && $0.note == note }
            ?? notes.firstIndex { $0.state == .free }
    }

    /// `rr_off` and a release.
    private func cut(_ voice: inout SoundVoice) {
        voice.setRates(attackDecay: SoundVoice.cutRates.attackDecay, sustainRelease: SoundVoice.cutRates.sustainRelease)
        voice.keyOff()
    }

    // MARK: - Updates

    private mutating func updateVolumes(of channel: Int, on voices: inout [SoundVoice]) {
        for index in notes.indices where notes[index].channel == channel && notes[index].state != .free {
            notes[index].updateVolume(channels[channel], bank: music.bank, isMono: isMono)
            applyVolume(of: index, to: &voices[index])
        }
    }

    private func applyVolume(of index: Int, to voice: inout SoundVoice) {
        (voice.left, voice.right) = chipVolume(of: index)
    }

    /// The volume of a note after the volume of the sequence. A wide channel turns the right side upside down.
    private func chipVolume(of index: Int) -> (left: Int, right: Int) {
        let right = (notes[index].right * volume) >> 7
        return ((notes[index].left * volume) >> 7, channels[notes[index].channel].isWide ? -right : right)
    }

    /// `pitch_calc`, which applies the bend of the channel without waiting for the next update.
    private mutating func refreshPitch(of channel: Int, on voices: inout [SoundVoice]) {
        for index in notes.indices where notes[index].channel == channel { applyBend(to: index, on: &voices) }
    }

    private mutating func applyBend(to index: Int, on voices: inout [SoundVoice]) {
        guard let tone = notes[index].tone else { return }

        let bend = channels[notes[index].channel].bend
        notes[index].bend = bend
        voices[index].pitch = MusicVoice.pitch(note: notes[index].note, bend: bend, tone: tone)
    }

    /// `midi_vsync`. Released notes follow the volume of the sequence and pitch bends too.
    private mutating func update(_ voices: inout [SoundVoice]) {
        for index in notes.indices where notes[index].tone != nil {
            if notes[index].bend != channels[notes[index].channel].bend { applyBend(to: index, on: &voices) }
            if volumeChanged { applyVolume(of: index, to: &voices[index]) }
        }
        volumeChanged = false
    }

    /// `SdAutoKeyOffCheck`.
    private mutating func releaseEnded(_ voices: inout [SoundVoice]) {
        for index in notes.indices where notes[index].state != .free && voices[index].status == .ended {
            if notes[index].state == .ended {
                voices[index].keyOff()
                notes[index].state = .free
            } else {
                notes[index].state = .ended
            }
        }
    }
}
