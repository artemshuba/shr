import AVFAudio
import SH1Assets
import SH1Game
import Synchronization

/// Plays the song and every effect of a location through one model of the sound chip.
@MainActor
final class ChipAudio {
    /// The chip that the audio thread reads. The main thread holds the lock only for a command.
    private final class Source: Sendable {
        private static let fullScale: Float = 32768

        private let songs: [MapMusic]
        private let chip: Mutex<SoundChip>

        /// - Parameter chip: Nil for a silent one.
        init(_ songs: [MapMusic], chip: SoundChip?) {
            self.songs = songs
            self.chip = Mutex(chip ?? SoundChip(songs))
        }

        func update<Value: Sendable>(_ command: (inout SoundChip) -> Value) -> Value {
            chip.withLock { command(&$0) }
        }

        func rewind() {
            let first = SoundChip(songs)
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

    /// Nil if the location has no sounds, or if the system cannot play them.
    ///
    /// - Parameters:
    ///   - mix: What the location begins with.
    ///   - last: The sound of the location before this one. The same song plays on.
    init?(map: MapScene, mix: MusicMix?, after last: ChipAudio?, output: SoundOutput) {
        guard map.sounds != nil else { return nil }

        self.output = output
        let songs = map.songs.isEmpty ? [.silence(at: map.location)] : map.songs
        let source = Source(songs, chip: last?.source.update { $0.continued(with: songs, mix: mix) })
        self.source = source
        guard output.attempt(Self.name, { try Self.connect(source, to: engine) }) != nil else { return nil }
    }

    /// Sets the volumes of a song. Its first mix starts it, and nil ends it.
    func apply(_ mix: MusicMix?) {
        source.update { $0.apply(mix) }
        if mix != nil { start() }
    }

    /// - Parameter id: Names the effect for ``update(_:mix:)`` and ``release(_:)``.
    func play(_ effect: SoundEffect, id: Int? = nil, mix: CombatMix) {
        perform { _ = $0.play(effect, id: id, left: mix.left, right: mix.right, fine: mix.fine) }
    }

    func update(_ id: Int, mix: CombatMix) {
        source.update { $0.update(id, left: mix.left, right: mix.right) }
    }

    /// Lets an effect fade out as its envelope says.
    func release(_ id: Int) {
        source.update { $0.release(id) }
    }

    /// Runs several commands at once and starts the output.
    func perform(_ commands: (inout SoundChip) -> Void) {
        source.update(commands)
        start()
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
        guard !output.isMuted else { return }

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
