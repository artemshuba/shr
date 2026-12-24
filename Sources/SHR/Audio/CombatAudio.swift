import AVFAudio
import SH1Assets
import SH1Game

/// Weapon, impact and enemy sounds of an encounter, and the motor of a gas tool.
@MainActor
final class CombatAudio {
    private let output: SoundOutput
    private var motor: MotorAudio?
    /// The player of every lasting sound. Nil after a failure, which would come again on every frame.
    private var loops: [CombatCue: AVAudioPlayer?] = [:]
    private var channels: [(sample: CombatSound.Sample, player: AVAudioPlayer)] = []

    init(output: SoundOutput) {
        self.output = output
    }

    /// Plays the cues of the last simulation update in simulation order. A stop
    /// can cancel a voice that started in an earlier step of the same display frame.
    func play(_ combat: CombatScene, assets: CombatAssets) {
        updateMotor(combat, assets: assets)
        updateLoops(combat.loops, assets: assets)
        channels.removeAll { !$0.player.isPlaying }
        for event in combat.sounds {
            if case .stop(let cue) = event.sample {
                stop(cue)
            } else if let wave = wave(for: event, assets: assets) {
                play(event, wave: wave)
            }
        }
    }

    func pauseMotor() {
        motor?.pause()
    }

    func stop() {
        stopMotor()
        for player in loops.values { output.stop(player) }
        loops.removeAll()
        for channel in channels { output.stop(channel.player) }
        channels.removeAll()
    }

    private func updateMotor(_ combat: CombatScene, assets: CombatAssets) {
        let active = combat.gasVoices
        if let motor, motor.weapon != combat.weapon || active.isEmpty { stopMotor() }
        guard !active.isEmpty else { return }

        let motor = self.motor ?? MotorAudio(combat.weapon, assets: assets, output: output)
        self.motor = motor
        motor.apply(active)
    }

    private func updateLoops(_ active: [CombatLoop], assets: CombatAssets) {
        for (cue, player) in loops where !active.contains(where: { $0.cue == cue }) {
            output.stop(player)
            loops[cue] = nil
        }
        for loop in active {
            if loops[loop.cue] == nil { loops.updateValue(start(loop.cue, assets: assets), forKey: loop.cue) }
            loops[loop.cue]??.apply(loop.mix)
        }
    }

    /// Silent until its volumes are set.
    private func start(_ cue: CombatCue, assets: CombatAssets) -> AVAudioPlayer? {
        let name = String(describing: cue)
        guard let wave = assets.cues[cue]?.wave, let player = output.player(for: wave, named: name) else { return nil }

        player.numberOfLoops = -1
        player.volume = 0
        output.play(player, named: name)
        return player
    }

    private func stopMotor() {
        motor?.stop()
        motor = nil
    }

    private func stop(_ cue: CombatCue) {
        for channel in channels where channel.sample == .cue(cue) { output.stop(channel.player) }
        channels.removeAll { $0.sample == .cue(cue) }
    }

    private func wave(for event: CombatSound, assets: CombatAssets) -> Data? {
        switch event.sample {
        case .stop: nil
        case .cue(let cue): assets.cues[cue]?.wave(fine: event.mix.fine)
        case .attack(let weapon): assets[weapon].attack
        case .reload(let weapon): assets[weapon].reload
        case .empty(let weapon): assets[weapon].empty
        case .impact(let weapon): assets[weapon].impact
        }
    }

    private func play(_ event: CombatSound, wave: Data) {
        let name = String(describing: event.sample)
        guard event.mix.isAudible, let player = output.player(for: wave, named: name) else { return }

        player.apply(event.mix)
        output.play(player, named: name)
        channels.append((event.sample, player))
    }
}
