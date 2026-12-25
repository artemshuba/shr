import AVFAudio
import SH1Game
import SHCore

/// Plays the chip as plain stereo, as the PlayStation does.
@MainActor
final class StereoOutput: ChipOutput {
    private static let name = "sound chip"

    let hold = 0
    private(set) var hasFailed = false
    var isRunning: Bool { engine.isRunning }

    private let output: SoundOutput
    private let engine = AVAudioEngine()

    init(_ player: ChipPlayer, output: SoundOutput) throws {
        self.output = output
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(SoundChip.sampleRate), channels: 2)
        else { throw CocoaError(.fileReadCorruptFile) }

        let node = AVAudioSourceNode(format: format, renderBlock: Self.renderer(of: player))
        engine.attach(node)
        try engine.connectNode(node, to: engine.mainMixerNode, format: format)
    }

    /// A change of the output device stops the engine as well.
    func start() {
        guard !output.isMuted else { return }

        // Trying again on every update would stall the game.
        hasFailed = output.attempt(Self.name) { try engine.start() } == nil
    }

    func pause() {
        engine.pause()
    }

    func rest() {
        engine.stop()
        hasFailed = false
    }

    func close() {
        engine.stop()
    }

    func prepare(_ commands: [ChipCommand], batch: Int, camera: CameraPose) -> [ChipCommand] {
        commands
    }

    /// Built outside the main actor: the audio thread calls the result.
    private nonisolated static func renderer(of player: ChipPlayer) -> AVAudioSourceNodeRenderBlock {
        { _, _, frames, buffers in
            let channels = UnsafeMutableAudioBufferListPointer(buffers)
            guard channels.count == 2, let left = channels[0].mData, let right = channels[1].mData
            else { return noErr }

            player.render(
                left: .init(start: left.assumingMemoryBound(to: Float.self), count: Int(frames)),
                right: .init(start: right.assumingMemoryBound(to: Float.self), count: Int(frames)))
            return noErr
        }
    }
}
