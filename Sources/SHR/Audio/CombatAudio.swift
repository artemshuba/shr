import AVFAudio
import SH1Assets
import SH1Game

/// Weapon, impact and enemy sounds of an encounter, and the motor of a gas tool.
@MainActor
final class CombatAudio {
    private static let screamName = "scream"

    private let chip: ChipAudio?
    private let output: SoundOutput
    private var player = CombatSoundPlayer()
    /// Harry in the jaws of the Split Head. The original plays it from the disc.
    private var scream: AVAudioPlayer?

    init(chip: ChipAudio?, output: SoundOutput) {
        self.chip = chip
        self.output = output
    }

    /// Plays the cues of the last simulation update.
    func play(_ combat: CombatScene, assets: CombatAssets) {
        chip?.perform { player.play(combat, assets: assets, on: &$0) }
        guard combat.harryScreams else { return }

        scream = output.player(for: assets.splitHead.scream, named: Self.screamName)
        output.play(scream, named: Self.screamName)
    }

    func stop() {
        chip?.perform { player.stop(on: &$0) }
        output.stop(scream)
    }
}
