import SHCore
import SH1Assets

/// What both sides of an encounter write to. Random draws, effects and sounds
/// keep one order across the player and the enemies.
struct CombatField: Sendable {
    var random: CombatRandom
    var effects = CombatEffects()
    var strayShots = StrayShots()
    var sounds: [CombatSound] = []
    var listener = CombatListener(player: .zero, camera: CameraPose(position: .zero, yaw: 0, pitch: 0))
    /// The noise that enemies hear. It halves on each player update.
    var noise: UInt8 = 0

    init(random: CombatRandom) {
        self.random = random
    }

    mutating func play(_ sample: CombatSound.Sample, at point: SIMD3<Float>, volume: Int, pitch: Int? = nil) {
        sounds.append(listener.sound(sample, at: point, volume: volume, pitch: pitch))
    }

    /// Plays a sound at Harry's position.
    mutating func play(_ sample: CombatSound.Sample, volume: Int) {
        play(sample, at: listener.player, volume: volume)
    }

    /// Spawns blood at a contact. `owner` is the slot that it follows, or -1 for Harry.
    mutating func bleed(
        at point: SIMD3<Float>, size: Int, owner: Int, blood: BloodSource, anchor: SIMD3<Float>,
        on collision: TownCollision
    ) {
        effects.hit(
            at: point, size: size, owner: owner, blood: blood, anchor: anchor, camera: listener.camera,
            surface: collision.bloodSurface, random: &random)
    }

    /// Runs an enemy's update with the shared random stream. A pool that it
    /// spills belongs to its slot.
    mutating func act<Result>(
        in slot: Int, on collision: TownCollision,
        _ update: (inout CombatRandom, BloodLayout.Emit) -> Result
    ) -> Result {
        update(&random) { layout, point, heading, stream in
            effects.spill(
                layout, owner: slot, at: point, yaw: heading, surface: collision.bloodSurface, random: &stream)
        }
    }
}

extension TownPlayer {
    /// The point that blood on Harry follows.
    var bloodAnchor: SIMD3<Float> { position + [0, 1.1, 0] }
}
