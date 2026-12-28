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
    /// How loud the line is before ``ChipAudio/master``.
    private var volume: Float = 1

    init(map: MapScene, chip: ChipAudio?, output: SoundOutput) {
        self.map = map
        self.chip = chip
        self.output = output
    }

    /// Plays the voice of the last simulation update.
    func play(_ world: World) {
        defer { fade(to: world.masterVolume, level: world.voiceLevel) }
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
        volume = (chip?.levels ?? SoundLevels()).volume(ofLine: command)
        player?.volume = volume
        output.play(player, named: name)
    }

    /// - Parameter level: How far the line itself has faded.
    private func fade(to master: MasterVolume, level: Float) {
        guard let player else { return }

        let share = level * volume * Float(master.level) / Float(MasterVolume.full)
        if player.volume != share { player.volume = share }
    }
}
