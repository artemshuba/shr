import AVFAudio
import SH1Assets
import SH1Game

/// A gas tool owns a small, fixed graph while its motor is live.
/// Keep the play heads through contact fades. Only the drill run
/// tone changes speed, together with pitch, when power runs out.
@MainActor
final class MotorAudio {
    private struct Loop {
        let player: AVAudioPlayerNode
        let speed: AVAudioUnitVarispeed?
        let buffer: AVAudioPCMBuffer

        init(_ channel: GasVoice.Channel, tone: MapSound, engine: AVAudioEngine) throws {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(tone.sampleRate), channels: 1),
                let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(tone.samples.count)),
                let dst = data.floatChannelData?[0]
            else { throw CocoaError(.fileReadCorruptFile) }

            data.frameLength = data.frameCapacity
            for i in tone.samples.indices { dst[i] = Float(tone.samples[i]) / 32768 }
            buffer = data
            player = AVAudioPlayerNode()
            engine.attach(player)
            if channel == .drill {
                let unit = AVAudioUnitVarispeed()
                speed = unit
                engine.attach(unit)
                try engine.connectNode(player, to: unit, format: format)
                try engine.connectNode(unit, to: engine.mainMixerNode, format: format)
            } else {
                speed = nil
                try engine.connectNode(player, to: engine.mainMixerNode, format: format)
            }
        }

        func update(_ voice: GasVoice?) throws {
            guard let voice else {
                if player.isPlaying { player.stop() }
                return
            }

            let mix = voice.mix
            let peak = max(mix.left, mix.right)
            player.volume = Float(peak) / 127
            player.pan = peak > 0 ? Float(mix.right - mix.left) / Float(peak) : 0
            speed?.rate = voice.rate(sampleRate: Int(buffer.format.sampleRate))
            guard !player.isPlaying else { return }

            player.scheduleBuffer(buffer, at: nil, options: .loops)
            do {
                try player.playAudio()
            } catch {
                player.stop()
                throw error
            }
        }
    }

    let weapon: Weapon
    private let output: SoundOutput
    private let engine = AVAudioEngine()
    private var voices: [GasVoice.Channel: Loop] = [:]

    init(_ weapon: Weapon, assets: CombatAssets, output: SoundOutput) {
        self.weapon = weapon
        self.output = output
        let channels: [GasVoice.Channel] = weapon == .drill ? [.pull, .drill, .contact] : [.saw, .contact]
        for channel in channels {
            guard let tone = channel.tone(in: assets[weapon]) else { continue }

            voices[channel] = output.attempt(name(channel)) {
                try Loop(channel, tone: tone, engine: engine)
            }
        }
    }

    /// Restarts the engine after ``pause()`` with its play heads in place.
    func apply(_ active: [GasVoice]) {
        guard engine.isRunning || output.attempt("\(weapon) motor", { try engine.start() }) != nil else { return }

        for (channel, loop) in voices {
            output.attempt(name(channel)) {
                try loop.update(active.first { $0.channel == channel })
            }
        }
    }

    func pause() {
        engine.pause()
    }

    func stop() {
        for loop in voices.values { loop.player.stop() }
        engine.stop()
    }

    private func name(_ channel: GasVoice.Channel) -> String {
        "\(weapon) \(channel)"
    }
}
