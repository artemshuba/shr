import SHCore
import SH1Assets

/// What both sides of an encounter write to. Random draws, effects and sounds
/// keep one order across the player and the enemies.
struct CombatField: Sendable {
    /// Where a lasting sound is silent, metres from Harry.
    static let loopRange: Float = 16

    var random: CombatRandom
    var effects = CombatEffects()
    var strayShots = StrayShots()
    var sounds: [CombatSound] = []
    /// What makes the controller shake on this update.
    var shakes: [Vibration.Request] = []
    /// Lasting sounds, which keep their volumes until the enemy sets new ones or stops them.
    private(set) var loops: [CombatLoop] = []
    var listener = CombatListener(player: .zero, camera: CameraPose(position: .zero, yaw: 0, pitch: 0))
    /// The noise that enemies hear. It halves on each player update.
    var noise: UInt8 = 0

    /// The voice that the fight has begun since the last ``CombatScene/clearSounds()``, by its number for SD_Call.
    var voiceCommand: Int?
    /// What has happened since the world has last read it.
    var count = FightCount()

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

    /// Starts a lasting sound or sets its volumes and its pitch. It fades evenly with the distance from Harry.
    ///
    /// - Parameter pitch: Added to its own one, in units of 1/2048 of 44.1 kHz.
    mutating func loop(_ cue: CombatCue, at point: SIMD3<Float>, volume: Int, pitch: Int = 0, player: SIMD3<Float>) {
        let mix = CombatMix(
            loopAt: point, volume: volume, range: Self.loopRange, trim: CombatSound.Sample.cue(cue).trim,
            player: player,
            camera: listener.camera)
        if let index = loops.firstIndex(where: { $0.cue == cue }) {
            loops[index].mix = mix
            loops[index].pitchChange = pitch * 2
        } else {
            loops.append(CombatLoop(cue: cue, mix: mix, pitchChange: pitch * 2))
        }
    }

    mutating func stopLoop(_ cue: CombatCue) {
        loops.removeAll { $0.cue == cue }
    }

    /// Plays the sound of a hit, which an enemy may replace with its own.
    mutating func hit(_ enemy: any CombatEnemy, with sample: CombatSound.Sample?, at point: SIMD3<Float>) {
        if let cue = enemy.hitCue {
            play(.cue(cue), at: point, volume: 128)
        } else if let sample {
            play(sample, at: point, volume: 192)
        }
    }

    /// Spawns blood at a contact. `owner` is the slot that it follows, or -1 for Harry. Nil if it follows nobody.
    mutating func bleed(
        at point: SIMD3<Float>, size: Int, owner: Int?, blood: BloodSource?, anchor: SIMD3<Float>,
        bullet: Wounds.Bullet? = nil, sprays: Bool = true, on collision: TownCollision
    ) {
        effects.hit(
            at: point, size: size, owner: owner, blood: blood, anchor: anchor, bullet: bullet, sprays: sprays,
            camera: listener.camera, surface: collision.bloodSurface, random: &random)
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
