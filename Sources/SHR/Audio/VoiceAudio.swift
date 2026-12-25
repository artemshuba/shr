import AVFAudio
import SH1Assets
import SH1Game

/// Every voice of a location: the lines of its scenes and what Harry cries out in a fight.
///
/// The original streams them from the disc one at a time, so a new voice takes the place of the last.
@MainActor
final class VoiceAudio {
    private let map: MapScene
    private let output: SoundOutput
    private var player: AVAudioPlayer?

    init(map: MapScene, output: SoundOutput) {
        self.map = map
        self.output = output
    }

    /// Plays the voice of the last simulation update.
    func play(_ world: World) {
        guard !world.isSilenced else { return }

        if world.hasRestored || world.stopsVoice { stop() }
        if let cue = world.voiceCue, let voices = map.media?.voices, voices.indices.contains(cue) {
            speak(voices[cue], number: cue)
        }
        if let command = world.voiceCommand, let voice = map.voice(command) { speak(voice, number: command) }
    }

    func stop() {
        output.stop(player)
    }

    /// - Parameter number: Names the voice in the log if it fails.
    private func speak(_ voice: Data, number: Int) {
        let name = "voice \(number)"
        stop()
        player = output.player(for: voice, named: name)
        output.play(player, named: name)
    }
}
