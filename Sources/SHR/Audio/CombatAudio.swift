import SH1Assets
import SH1Game

/// Weapon, impact and enemy sounds of an encounter, and the motor of a gas tool.
@MainActor
final class CombatAudio {
    private let chip: ChipAudio?
    private var player = CombatSoundPlayer()

    init(chip: ChipAudio?) {
        self.chip = chip
    }

    /// Plays the cues of the last simulation update.
    func play(_ combat: CombatScene, assets: CombatAssets) {
        chip?.perform { player.play(combat, assets: assets, on: &$0) }
    }

    func stop() {
        chip?.perform { player.stop(on: &$0) }
    }
}
