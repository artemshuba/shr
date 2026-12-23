import AVFAudio
import SH1Game

extension AVAudioPlayer {
    /// Sets the volume and the balance the original would give a voice.
    func apply(_ mix: CombatMix) {
        let peak = max(mix.left, mix.right)
        guard peak > 0 else {
            volume = 0
            return
        }

        pan = Float(mix.right - mix.left) / Float(peak)
        volume = Float(peak) / 127
    }
}
