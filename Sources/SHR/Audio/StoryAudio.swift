import AVFAudio
import SH1Assets
import SH1Game

/// Ambience, voices and footsteps of the opening.
@MainActor
final class StoryAudio {
    private let output: SoundOutput
    private let concrete: MapSound?
    private let voices: [Data]
    private let ambience, alley, cherylStep: AVAudioPlayer?
    private var harryStep, voice: AVAudioPlayer?

    init(map: MapScene, output: SoundOutput) {
        self.output = output
        concrete = map.opening?.concrete
        voices = map.media?.voices ?? []
        ambience = map.opening.flatMap { output.player(for: $0.ambience.wave, named: "ambience") }
        alley = map.opening.flatMap { output.player(for: $0.alley.wave, named: "alley") }
        cherylStep = map.opening.flatMap { output.player(for: $0.footstep.wave, named: "Cheryl’s footstep") }

        // Sd_SfxPlay at default SE volume, entry -20, Q8 attenuation 144.
        let level = 127 - 20
        ambience?.volume = Float(level - level * 144 / 255) / 127
        ambience?.numberOfLoops = -1
        ambience?.prepareToPlay()
        cherylStep?.enableRate = true
        cherylStep?.prepareToPlay()
    }

    func playAmbience() {
        output.play(ambience, named: "ambience")
    }

    /// Plays the cues of the last simulation update.
    func play(_ world: World, ambienceWasPlaying: Bool) {
        if world.openingAmbience && !ambienceWasPlaying { playAmbience() }
        if let cue = world.voiceCue { speak(cue) }
        if let pan = world.harryFootstepPan { stepHarry(pan: pan) }
        if let pan = world.alleySoundPan { playAlley(pan: pan) }
        if let pan = world.footstepPan { stepCheryl(pan: pan) }
    }

    /// The movie is silent. The ambience continues after it from the same point.
    func pauseForMovie() {
        output.stop(ambience)
        stopSteps()
    }

    func stopSteps() {
        output.stop(harryStep)
        output.stop(cherylStep)
    }

    func stopVoice() {
        output.stop(voice)
    }

    /// Silences the scene and rewinds its ambience.
    func rewind() {
        output.stop(harryStep)
        output.stop(alley)
        output.stop(ambience)
        ambience?.currentTime = 0
    }

    private func speak(_ cue: Int) {
        guard voices.indices.contains(cue) else { return }

        output.stop(voice)
        voice = output.player(for: voices[cue], named: "voice \(cue)")
        output.play(voice, named: "voice \(cue)")
    }

    // Separate voice from Cheryl’s footsteps.
    private func stepHarry(pan: Float) {
        guard let concrete else { return }

        let name = "Harry’s footstep"
        output.stop(harryStep)
        harryStep = output.player(for: concrete.concreteWave(pitch: .random(in: -16...15)), named: name)
        // The camera is within the attenuation cap during OPEN.
        harryStep?.volume = 0.25 * 2
        harryStep?.pan = pan
        output.play(harryStep, named: name)
    }

    private func playAlley(pan: Float) {
        alley?.pan = pan
        alley?.volume = 0.5
        alley?.currentTime = 0
        output.play(alley, named: "alley")
    }

    private func stepCheryl(pan: Float) {
        cherylStep?.pan = pan
        cherylStep?.volume = .random(in: 0.32...0.44)
        cherylStep?.rate = .random(in: 0.97...1.03)
        cherylStep?.currentTime = 0
        output.play(cherylStep, named: "Cheryl’s footstep")
    }
}
