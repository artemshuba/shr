import AVFAudio
import SH1Assets
import SH1Game
import Synchronization

/// Plays the song of a story map while the world sets its volumes.
@MainActor
final class MusicAudio {
    /// The song that the audio thread reads. The main thread holds the lock only to set volumes.
    private final class Source: Sendable {
        private static let fullScale: Float = 32768

        private let music: MapMusic
        private let player: Mutex<SongPlayer>

        init(_ music: MapMusic) {
            self.music = music
            player = Mutex(SongPlayer(music))
        }

        func apply(_ mix: MusicMix) {
            player.withLock { $0.apply(mix) }
        }

        func rewind() {
            let first = SongPlayer(music)
            player.withLock { $0 = first }
        }

        nonisolated func render(_ frames: Int, into channels: UnsafeMutableAudioBufferListPointer) {
            guard channels.count == 2,
                let left = channels[0].mData?.assumingMemoryBound(to: Float.self),
                let right = channels[1].mData?.assumingMemoryBound(to: Float.self)
            else { return }

            player.withLock { player in
                for frame in 0..<frames {
                    let sample = player.next()
                    left[frame] = Float(sample.left) / Self.fullScale
                    right[frame] = Float(sample.right) / Self.fullScale
                }
            }
        }
    }

    private static let name = "music"

    var isPaused = false {
        didSet {
            guard isPaused != oldValue, isStarted else { return }

            if isPaused { engine.pause() } else { resume() }
        }
    }
    private let output: SoundOutput
    private let source: Source
    private let engine = AVAudioEngine()
    private var isStarted = false
    /// The system refused to start the engine. Trying again on every update would stall the game.
    private var hasFailed = false

    /// Nil if the map has no music, or if the system cannot play it.
    init?(map: MapScene, output: SoundOutput) {
        guard let music = map.music else { return nil }

        self.output = output
        let source = Source(music)
        self.source = source
        guard output.attempt(Self.name, { try Self.connect(source, to: engine) }) != nil else { return nil }
    }

    /// Follows the world. The first mix starts the song.
    func play(_ mix: MusicMix?) {
        guard let mix else { return }

        source.apply(mix)
        isStarted = true
        // A change of the output device stops the engine as well.
        if !isPaused && !hasFailed && !engine.isRunning { resume() }
    }

    /// Silences the song. The next mix starts it from the beginning.
    func stop() {
        engine.stop()
        isStarted = false
        hasFailed = false
        source.rewind()
    }

    private func resume() {
        hasFailed = output.attempt(Self.name) { try engine.start() } == nil
    }

    private static func connect(_ source: Source, to engine: AVAudioEngine) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(SongPlayer.sampleRate), channels: 2)
        else { throw CocoaError(.fileReadCorruptFile) }

        let node = AVAudioSourceNode(format: format) { @Sendable _, _, frames, buffers in
            source.render(Int(frames), into: UnsafeMutableAudioBufferListPointer(buffers))
            return noErr
        }
        engine.attach(node)
        try engine.connectNode(node, to: engine.mainMixerNode, format: format)
    }
}
