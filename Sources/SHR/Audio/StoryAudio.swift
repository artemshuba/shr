import AVFAudio
import SH1Assets
import SH1Game

/// Ambience, voices and footsteps of the opening.
@MainActor
final class StoryAudio {
    private let output: SoundOutput
    private let track: OpeningTrack?
    private let voices: [Data]
    private let ambience, alley, lockedDoor, lighter, wheel, darkness, rain: AVAudioPlayer?
    private var voice: AVAudioPlayer?
    /// Every step has a voice of its own and rings out under the next one.
    private var steps: [AVAudioPlayer] = []
    private var isRaining = false

    /// SD_Call plays without attenuation or position, at the table volume of 127 - 20.
    private static let gateVolume: Float = 107 / 127

    init(map: MapScene, output: SoundOutput) {
        self.output = output
        track = map.opening
        voices = map.media?.voices ?? []
        ambience = map.opening.flatMap { output.player(for: $0.ambience.wave, named: "ambience") }
        alley = map.opening.flatMap { output.player(for: $0.alley.wave, named: "alley") }
        lockedDoor = map.opening.flatMap { output.player(for: $0.lockedDoor.wave, named: "locked door") }
        lighter = map.opening.flatMap { output.player(for: $0.lighter.wave, named: "lighter") }
        wheel = map.opening.flatMap { output.player(for: $0.wheel.wave, named: "wheel") }
        darkness = map.opening.flatMap { output.player(for: $0.darkness.wave, named: "darkness") }
        rain = map.opening.flatMap { output.player(for: $0.rain.wave, named: "rain") }

        // Sd_SfxPlay at default SE volume, entry -20, Q8 attenuation 144.
        let level = 127 - 20
        ambience?.volume = Float(level - level * 144 / 255) / 127
        for loop in [ambience, wheel, darkness, rain] {
            loop?.numberOfLoops = -1
            loop?.prepareToPlay()
        }
    }

    func playAmbience() {
        output.play(ambience, named: "ambience")
    }

    /// Plays the cues of the last simulation update.
    func play(_ world: World, ambienceWasPlaying: Bool) {
        if world.openingAmbience && !ambienceWasPlaying { playAmbience() }
        if !world.openingAmbience && ambienceWasPlaying { output.stop(ambience) }
        playWheel(world.wheelMix)
        if let cue = world.voiceCue { speak(cue) }
        if let mix = world.alleyCue { play(alley, named: "alley", mix: mix, gain: track?.alley.gain) }
        switch world.doorCue {
        case .opens: play(alley, named: "gate", pan: 0, volume: Self.gateVolume)
        case .isLocked(let mix): play(lockedDoor, named: "locked door", mix: mix, gain: track?.lockedDoor.gain)
        case nil: break
        }
        if let mix = world.lighterCue { play(lighter, named: "lighter", mix: mix, gain: track?.lighter.gain) }
        switch world.darknessCue {
        case .begins: play(darkness, named: "darkness", pan: 0, volume: Self.darknessVolume(attenuation: 224))
        case .deepens: play(darkness, named: "darkness", pan: 0, volume: Self.darknessVolume(attenuation: 192))
        case nil: break
        }
        playRain(volume: world.weather.rainVolume)
        for step in world.footsteps { play(step) }
    }

    /// The movie is silent. The ambience continues after it from the same point.
    func pauseForMovie() {
        output.stop(ambience)
        stopSteps()
    }

    func stopSteps() {
        for step in steps { output.stop(step) }
        steps.removeAll()
    }

    func stopVoice() {
        output.stop(voice)
    }

    /// Silences the scene and rewinds its ambience.
    func rewind() {
        stopSteps()
        output.stop(alley)
        output.stop(lockedDoor)
        output.stop(lighter)
        for loop in [ambience, wheel, darkness, rain] {
            output.stop(loop)
            loop?.currentTime = 0
        }
        isRaining = false
    }

    /// Sd_SfxPlay at the table volume of 127 - 100, less a Q8 attenuation.
    private static func darknessVolume(attenuation: Int) -> Float {
        let level = 127 - 100
        return Float(level - level * attenuation / 255) / 127
    }

    private func playRain(volume: Float) {
        guard volume > 0 else { return }

        rain?.volume = volume
        guard !isRaining else { return }

        isRaining = true
        output.play(rain, named: "rain")
    }

    /// The loop keeps running out of earshot, as the voice of the original does.
    private func playWheel(_ mix: CombatMix?) {
        guard let mix, let wheel else { return }

        wheel.apply(mix, gain: track?.wheel.gain ?? 1)
        if !wheel.isPlaying { output.play(wheel, named: "wheel") }
    }

    private func speak(_ cue: Int) {
        guard voices.indices.contains(cue) else { return }

        output.stop(voice)
        voice = output.player(for: voices[cue], named: "voice \(cue)")
        output.play(voice, named: "voice \(cue)")
    }

    private func play(_ step: StoryFootstep) {
        let sound: MapSound?, name: String
        switch step.walker {
        case .harry(let cue): (sound, name) = (track?.steps[cue], "Harry’s footstep")
        case .cheryl: (sound, name) = (track?.footstep, "Cheryl’s footstep")
        }
        guard step.mix.isAudible, let sound,
            let player = output.player(for: sound.wave(fine: step.mix.fine), named: name)
        else { return }

        steps.removeAll { !$0.isPlaying }
        steps.append(player)
        player.apply(step.mix, gain: sound.gain)
        output.play(player, named: name)
    }

    private func play(_ player: AVAudioPlayer?, named name: String, mix: CombatMix, gain: Float?) {
        guard mix.isAudible else { return }

        player?.apply(mix, gain: gain ?? 1)
        player?.currentTime = 0
        output.play(player, named: name)
    }

    private func play(_ player: AVAudioPlayer?, named name: String, pan: Float, volume: Float) {
        player?.pan = pan
        player?.volume = volume
        player?.currentTime = 0
        output.play(player, named: name)
    }
}
