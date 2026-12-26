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
    /// movie_main sets the CD to 80, and SdSetSerialVol gives a voice 84.
    private static let movieVolume: Float = 80.0 / 84
    /// EUR g_Vab_InfoTable.volumeMin of the siren, sound 1359.
    private static let sirenTrim = -100

    private let output: SoundOutput
    private let chip: ChipAudio?
    private let sounds: StorySounds?
    private let voices: [Data]
    /// The numbers of ``voices`` for SD_Call.
    private let commands: [Int]
    /// Has the lines that the functions of the map play.
    private let story: MapStory?
    private var voice: AVAudioPlayer?
    private var movie: AVAudioPlayer?
    /// The loops that have started. Each of them starts once.
    private var loops = Set<StorySounds.Cue>()

    init(map: MapScene, chip: ChipAudio?, output: SoundOutput) {
        self.output = output
        self.chip = chip
        sounds = map.sounds
        voices = map.media?.voices ?? []
        commands = map.media?.commands ?? []
        story = map.story
    }

    /// Does nothing while the ambience is already playing.
    func playAmbience() {
        if loops.insert(.ambience).inserted { play(.ambience, mix: Self.ambienceMix) }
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
        if world.stopsWheel { stopWheel() } else if let mix = world.wheelMix { playLoop(.wheel, mix: mix) }
        if let mix = world.pitMix { playLoop(.pit, mix: mix) }
        if world.stopsVoice { stopVoice() }
        if let cue = world.voiceCue, voices.indices.contains(cue) { speak(voices[cue], command: commands[cue]) }
        if let command = world.voiceCommand, let line = story?.voice(command) { speak(line, command: command) }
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
        if world.radio.isEmpty { stopRadio() } else { playRadio(world.radio) }
        for step in world.footsteps { play(step) }
        for sound in world.sceneSounds { play(sound) }
        playOmen(world.omenMix)
        chip?.apply(world.musicMix)
    }

    private func trim(of cue: StorySounds.Cue) -> Int { sounds?.trim(of: cue) ?? cue.trim }

    func stopVoice() {
        output.stop(voice)
    }

    /// Starts the sound of the movie, if it has any.
    func play(_ media: StoryMedia) {
        guard let soundtrack = media.soundtrack else { return }

        movie = output.player(for: soundtrack, named: "movie")
        movie?.volume = Self.movieVolume
        output.play(movie, named: "movie")
    }

    func stopMovie() {
        output.stop(movie)
        movie = nil
    }

    /// Silences the song and the effects. The next update starts the song over.
    func stop() {
        chip?.stop()
        loops.removeAll()
    }

    private func stopAmbience() {
        chip?.release(StorySounds.Cue.ambience.rawValue)
        loops.remove(.ambience)
    }

    private func stopWheel() {
        chip?.release(StorySounds.Cue.wheel.rawValue)
        loops.remove(.wheel)
    }

    /// SD_Call starts both loops at the full volume of their entries, and the same frame sets their level.
    private func playRadio(_ sounds: [StorySound]) {
        for cue in [StorySounds.Cue.radioInterference, .radioStatic] where !sounds.contains(where: { $0.cue == cue }) {
            if loops.remove(cue) != nil { chip?.release(cue.rawValue) }
        }
        for (cue, mix) in sounds.map({ ($0.cue, $0.mix) }) {
            if loops.insert(cue).inserted {
                play(cue, mix: CombatMix(attenuation: 0, trim: trim(of: cue), fine: cue.fine))
            }
            chip?.update(cue.rawValue, mix: mix)
        }
    }

    private func stopRadio() {
        for cue in [StorySounds.Cue.radioInterference, .radioStatic] where loops.remove(cue) != nil {
            chip?.release(cue.rawValue)
        }
    }

    private func playRain(_ mix: CombatMix) {
        if loops.insert(.rain).inserted {
            play(.rain, mix: mix)
        } else {
            chip?.update(StorySounds.Cue.rain.rawValue, mix: mix)
        }
    }

    /// The loop keeps running out of earshot. SD_Call starts it at full volume, and the same frame sets its level.
    private func playLoop(_ cue: StorySounds.Cue, mix: CombatMix) {
        if loops.insert(cue).inserted { play(cue, mix: CombatMix(attenuation: 0)) }
        chip?.update(cue.rawValue, mix: mix)
    }

    /// The simulation starts it itself, more than once.
    private func playOmen(_ mix: CombatMix?) {
        if let mix {
            loops.insert(.omen)
            chip?.update(StorySounds.Cue.omen.rawValue, mix: mix)
        } else if loops.remove(.omen) != nil {
            chip?.release(StorySounds.Cue.omen.rawValue)
        }
    }

    private func speak(_ line: Data, command: Int) {
        let name = "voice \(command)"
        output.stop(voice)
        voice = output.player(for: line, named: name)
        voice?.volume = (chip?.levels ?? SoundLevels()).volume(ofLine: command)
        output.play(voice, named: name)
    }

    private func play(_ sound: StorySound) {
        switch sound.order {
        case .plays: play(sound.cue, mix: sound.mix)
        case .changes: chip?.update(sound.cue.rawValue, mix: sound.mix)
        case .stops: chip?.release(sound.cue.rawValue)
        }
    }

    private func play(_ step: StoryFootstep) {
        let effect =
            switch step.walker {
            case .harry(let cue), .cybil(let cue): sounds?.steps[cue] ?? sounds?[StorySounds.Cue(rawValue: cue.id)]
            case .cheryl: sounds?[.footstep]
            }
        guard let effect else { return }

        chip?.play(effect, mix: step.mix)
    }

    private func play(_ cue: StorySounds.Cue, mix: CombatMix) {
        guard let effect = sounds?[cue] else { return }

        chip?.play(effect, id: cue.rawValue, mix: mix)
    }
}
