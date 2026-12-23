import AVFAudio
import SH1Game

extension AVAudioPlayer {
    /// Sets the volume and the balance the original would give a voice.
    /// - Parameter gain: The volume stored with the sound in its bank.
    func apply(_ mix: CombatMix, gain: Float = 1) {
        let peak = max(mix.left, mix.right)
        guard peak > 0 else {
            volume = 0
            return
        }

        pan = Float(mix.right - mix.left) / Float(peak)
        volume = gain * Float(peak) / 127
    }
}
