import AVFAudio
import SH1Assets
import SH1Game
import SHCore

/// The sounds of the main menu and its movies.
@MainActor
final class TitleAudio {
    /// movie_main sets the CD to 80, and SdSetSerialVol gives a voice 84.
    private static let movieVolume: Float = 80.0 / 84

    var isPaused = false {
        didSet {
            output.isPaused = isPaused
            chip?.isPaused = isPaused
        }
    }
    var style: SoundStyle {
        didSet { chip?.style = style }
    }

    var levels: SoundLevels {
        get { chip?.levels ?? SoundLevels() }
        set { chip?.levels = newValue }
    }

    private let output: SoundOutput
    private let chip: ChipAudio?
    private let sounds: StorySounds
    private var movie: AVAudioPlayer?

    init(_ sounds: StorySounds, style: SoundStyle, output: SoundOutput) {
        self.sounds = sounds
        self.output = output
        self.style = style
        // SD_InitStruct sets the reverb that Combat Test has as well.
        chip = ChipAudio(songs: [.silentCrashSite], mix: nil, style: style, output: output)
    }

    func play(_ cues: [StorySounds.Cue]) {
        for cue in cues {
            let mix = CombatMix(attenuation: 0, trim: sounds.trim(of: cue))
            for tone in sounds.tones(of: cue) { chip?.play(tone, mix: mix) }
        }
        chip?.commit(camera: CameraPose(position: .zero, yaw: 0, pitch: 0))
    }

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
}
