import Foundation
import SH1Assets

/// What the sequencer remembers about one voice of the chip, `PORT` in EUR libsd/libsd.h.
struct MusicVoice: Sendable {
    /// `stat_16`. An ended voice is released at the second check after it stopped.
    enum State: Sendable {
        case free
        case playing
        case ended
    }

    /// `pbend_wk_4E`, a value that no bend has.
    static let unknownBend = -1
    /// Neutral positions of the bank, program and tone add up to this.
    private static let panOffset = 0xc0
    private static let center = 64
    private static let farRight = 127

    var state = State.free
    var channel = 0
    var note = 0
    /// The ID of an effect that may change or stop later, as in `g_Sd_AudioPlayingIdxList`.
    var effect: Int?
    /// The pitch that an effect started with, as in `g_Sd_AudioPlayingPitchList`.
    var pitch = 0
    var velocity = 0
    var program: SoundProgram?
    var tone: SoundTone?
    /// The bend that the pitch of the voice includes.
    var bend = unknownBend
    /// Before the volume of the sequence.
    private(set) var left = 0
    private(set) var right = 0

    /// `volume_calc`. Every step rounds down.
    mutating func updateVolume(_ channel: MusicChannel, bank: SoundBank, isMono: Bool) {
        guard let program, let tone else { return }

        // `midi_master_vol_538` stays at 127.
        var level = (bank.volume * 127 * channel.expression * channel.volume) >> 14
        level = (level * program.volume * tone.volume) >> 14
        let position = isMono ? Self.center : bank.pan + program.pan + tone.pan + channel.pan - Self.panOffset
        let pan = min(Self.farRight, max(0, position))
        left = level
        right = level
        if pan > Self.center {
            left = ((Self.center - (pan & 0x3f)) * level * 2) >> 7
        } else if pan < Self.center {
            right = (pan * level * 2) >> 7
        }

        left = (left * velocity) >> 7
        right = (right * velocity) >> 7
    }
}

extension MusicVoice {
    /// `pitch_bend_calc` and `Note2Pitch`. The table `PitchTbl` holds the same rounded powers.
    static func pitch(note: Int, bend: Int, tone: SoundTone) -> Int {
        var fine = note << 7
        if bend < center {
            fine -= tone.bendDown * 2 * (center - bend)
        } else if bend > center {
            fine += tone.bendUp * 2 * (bend - center + 1)
        }

        return pitch(fine: fine, tone: tone)
    }

    /// `fine` is the note in 1/128 semitones.
    static func pitch(fine: Int, tone: SoundTone) -> Int {
        let offset = fine - (tone.center << 7) + tone.shift
        let octave = Int((Double(offset) / Double(unitsPerOctave)).rounded(.down))
        let base = pitches[offset - octave * unitsPerOctave]
        return octave < 0 ? base >> -octave : base << octave
    }

    /// 128 steps for each semitone.
    private static let unitsPerOctave = 12 * 128
    /// One octave up from 44.1 kHz, which is 4096.
    private static let pitches = (0..<unitsPerOctave).map { Int(4096 * exp2(Double($0) / Double(unitsPerOctave))) }
}
