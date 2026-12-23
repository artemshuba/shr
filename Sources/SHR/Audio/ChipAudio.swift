import AVFAudio
import SH1Assets
import SH1Game
import Synchronization

/// Plays the song and the effects of a story map through one model of the sound chip.
@MainActor
final class ChipAudio {
    /// The chip that the audio thread reads. The main thread holds the lock only for a command.
    private final class Source: Sendable {
        private static let fullScale: Float = 32768

        private let music: MapMusic
        private let chip: Mutex<SoundChip>

        init(_ music: MapMusic) {
            self.music = music
            chip = Mutex(SoundChip(music))
        }

        func update<Value: Sendable>(_ command: (inout SoundChip) -> Value) -> Value {
            chip.withLock { command(&$0) }
        }

        func rewind() {
            let first = SoundChip(music)
            chip.withLock { $0 = first }
        }

        nonisolated func render(_ frames: Int, into channels: UnsafeMutableAudioBufferListPointer) {
            guard channels.count == 2,
                let left = channels[0].mData?.assumingMemoryBound(to: Float.self),
                let right = channels[1].mData?.assumingMemoryBound(to: Float.self)
            else { return }

            chip.withLock { chip in
                for frame in 0..<frames {
                    let sample = chip.next()
                    left[frame] = Float(sample.left) / Self.fullScale
                    right[frame] = Float(sample.right) / Self.fullScale
                }
            }
        }
    }

    private static let name = "sound chip"

    /// Holds every voice and the reverb in place.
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

    /// Sets the volumes of the song. The first mix starts it.
    func apply(_ mix: MusicMix) {
        source.update { $0.apply(mix) }
        start()
    }

    /// Returns the voice of the effect, or nil when all of them are busy.
    @discardableResult
    func play(_ effect: SoundEffect, mix: CombatMix) -> Int? {
        let voice = source.update { $0.play(effect, left: mix.left, right: mix.right, fine: mix.fine) }
        start()
        return voice
    }

    func setVolume(ofVoice index: Int, _ mix: CombatMix) {
        source.update { $0.setVolume(ofVoice: index, left: mix.left, right: mix.right) }
    }

    /// Lets an effect fade out as its envelope says.
    func release(voice index: Int) {
        source.update { $0.release(voice: index) }
    }

    /// Silences everything. The next mix starts the song from the beginning.
    func stop() {
        engine.stop()
        isStarted = false
        hasFailed = false
        source.rewind()
    }

    /// A change of the output device stops the engine as well.
    private func start() {
        isStarted = true
        if !isPaused && !hasFailed && !engine.isRunning { resume() }
    }

    private func resume() {
        hasFailed = output.attempt(Self.name) { try engine.start() } == nil
    }

    private static func connect(_ source: Source, to engine: AVAudioEngine) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(SoundChip.sampleRate), channels: 2)
        else { throw CocoaError(.fileReadCorruptFile) }

        let node = AVAudioSourceNode(format: format) { @Sendable _, _, frames, buffers in
            source.render(Int(frames), into: UnsafeMutableAudioBufferListPointer(buffers))
            return noErr
        }
        engine.attach(node)
        try engine.connectNode(node, to: engine.mainMixerNode, format: format)
    }
}
