import AVFAudio
import SH1Assets
import SH1Game

/// Every voice of a location: the lines of its scenes and what Harry cries out in a fight.
///
/// The original streams them from the disc one at a time, so a new voice takes the place of the last.
@MainActor
final class VoiceAudio {
    private let map: MapScene
    /// Has the volumes of the options.
    private let chip: ChipAudio?
    private let output: SoundOutput
    private var player: AVAudioPlayer?

    init(map: MapScene, chip: ChipAudio?, output: SoundOutput) {
        self.map = map
        self.chip = chip
        self.output = output
    }

    /// Plays the voice of the last simulation update.
    func play(_ world: World) {
        guard !world.isSilenced else { return }

        if world.stopsVoice { stop() }
        if let cue = world.voiceCue, let media = map.media, media.voices.indices.contains(cue) {
            speak(media.voices[cue], command: media.commands[cue])
        }
        if let command = world.voiceCommand, let voice = map.voice(command) { speak(voice, command: command) }
    }

    func stop() {
        output.stop(player)
    }

    /// - Parameter command: The number of the voice for SD_Call.
    private func speak(_ voice: Data, command: Int) {
        let name = "voice \(command)"
        stop()
        player = output.player(for: voice, named: name)
        player?.volume = (chip?.levels ?? SoundLevels()).volume(ofLine: command)
        output.play(player, named: name)
    }
}
