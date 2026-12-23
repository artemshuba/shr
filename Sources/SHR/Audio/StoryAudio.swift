import AVFAudio
import SH1Assets
import SH1Game

/// Music, effects and voices of the opening.
///
/// The movie stops none of them, as in the original.
@MainActor
final class StoryAudio {
    /// Q8 attenuation of sound 1361.
    private static let ambienceMix = CombatMix(attenuation: 144, trim: CombatMix.storyTrim)
    /// SD_Call plays a door without attenuation or position.
    private static let doorMix = CombatMix(attenuation: 0, trim: CombatMix.storyTrim)
    /// EUR g_Vab_InfoTable.volumeMin of the siren, sound 1359.
    private static let sirenTrim = -100

    var isPaused = false {
        didSet { chip?.isPaused = isPaused }
    }
    private let output: SoundOutput
    private let chip: ChipAudio?
    private let sounds: StorySounds?
    private let voices: [Data]
    private var voice: AVAudioPlayer?
    /// The chip voices of the loops, each of which starts once.
    private var ambience, wheel, rain: Int?

    init(map: MapScene, output: SoundOutput) {
        self.output = output
        chip = ChipAudio(map: map, output: output)
        sounds = map.opening?.sounds
        voices = map.media?.voices ?? []
    }

    /// Does nothing while the ambience is already playing.
    func playAmbience() {
        if ambience == nil { ambience = play(.ambience, mix: Self.ambienceMix) }
    }

    /// Plays the cues of the last simulation update.
    func play(_ world: World, ambienceWasPlaying: Bool) {
        // Nothing of this map sounds any more, not even its song.
        if world.isSilenced {
            stop()
            return
        }

        if world.openingAmbience && !ambienceWasPlaying { playAmbience() }
        if !world.openingAmbience && ambienceWasPlaying { stopAmbience() }
        if world.wheelchair.isRemoved { stopWheel() } else if let mix = world.wheelMix { playWheel(mix) }
        if let cue = world.voiceCue { speak(cue) }
        if let mix = world.alleyCue { play(.alley, mix: mix) }
        switch world.doorCue {
        case .opens: play(.alley, mix: Self.doorMix)
        case .isLocked(let mix): play(.lockedDoor, mix: mix)
        case nil: break
        }
        if let mix = world.lighterCue { play(.lighter, mix: mix) }
        // The first siren plays on under the second.
        switch world.darknessCue {
        case .begins: play(.darkness, mix: CombatMix(attenuation: 224, trim: Self.sirenTrim))
        case .deepens: play(.darkness, mix: CombatMix(attenuation: 192, trim: Self.sirenTrim))
        case .nightmare: play(.darkness, mix: CombatMix(attenuation: 208, trim: Self.sirenTrim))
        case nil: break
        }
        if let mix = world.rainMix { playRain(mix) }
        for step in world.footsteps { play(step) }
        if let mix = world.musicMix { chip?.apply(mix) }
    }

    func stopVoice() {
        output.stop(voice)
    }

    /// Silences the song and the effects. The next update starts the song over.
    func stop() {
        chip?.stop()
        ambience = nil
        wheel = nil
        rain = nil
    }

    private func stopAmbience() {
        if let ambience { chip?.release(voice: ambience) }
        ambience = nil
    }

    private func stopWheel() {
        if let wheel { chip?.release(voice: wheel) }
        wheel = nil
    }

    private func playRain(_ mix: CombatMix) {
        if let rain {
            chip?.setVolume(ofVoice: rain, mix)
        } else {
            rain = play(.rain, mix: mix)
        }
    }

    /// The loop keeps running out of earshot. SD_Call starts it at full volume, and the same frame sets its level.
    private func playWheel(_ mix: CombatMix) {
        if wheel == nil { wheel = play(.wheel, mix: CombatMix(attenuation: 0)) }
        if let wheel { chip?.setVolume(ofVoice: wheel, mix) }
    }

    private func speak(_ cue: Int) {
        guard voices.indices.contains(cue) else { return }

        output.stop(voice)
        voice = output.player(for: voices[cue], named: "voice \(cue)")
        output.play(voice, named: "voice \(cue)")
    }

    private func play(_ step: StoryFootstep) {
        let effect =
            switch step.walker {
            case .harry(let cue): sounds?.steps[cue]
            case .cheryl: sounds?[.footstep]
            }
        guard let effect else { return }

        chip?.play(effect, mix: step.mix)
    }

    @discardableResult
    private func play(_ cue: StorySounds.Cue, mix: CombatMix) -> Int? {
        guard let effect = sounds?[cue] else { return nil }

        return chip?.play(effect, mix: mix)
    }
}
