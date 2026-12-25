import SH1Assets

/// Plays the sounds of a fight on the sound chip. EUR sound/sd_call.c and chara/combat.c
/// `Combat_GasWeaponSfxUpdate`.
package struct CombatSoundPlayer: Sendable {
    /// The notes that `Combat_GasWeaponSfxAllStop` releases in the bank of the weapon.
    private static let motorNotes = 48...50

    private var weapon: Weapon?
    /// The channels of a gas tool that have started and not stopped, whether or not they found a voice.
    private var motor = Set<GasVoice.Channel>()
    /// The lasting sounds that have started and not stopped, whether or not they found a voice.
    private var lasting = Set<CombatCue>()
    /// What ``stop(on:)`` has to silence.
    private var started = Set<Int>()

    package init() {}

    /// Plays the sounds of the last simulation update in their order. A stop can cancel a sound
    /// that started earlier in the same update.
    package mutating func play(_ combat: CombatScene, assets: CombatAssets, on chip: inout some EffectPlayer) {
        run(combat.gasVoices, weapon: combat.weapon, assets: assets, on: &chip)
        play(combat.sounds, assets: assets, on: &chip)
        sustain(combat.loops, assets: assets, on: &chip)
    }

    /// Lets every sound of the fight fade out.
    package mutating func stop(on chip: inout some EffectPlayer) {
        for id in started { chip.release(id) }
        self = CombatSoundPlayer()
    }

    /// A sound out of earshot starts as well, since it takes a voice in the original.
    mutating func play(_ sounds: [CombatSound], assets: CombatAssets, on chip: inout some EffectPlayer) {
        for sound in sounds {
            let id = sound.sample.voiceID
            if case .stop = sound.sample {
                chip.release(id)
            } else if let effect = assets.effect(for: sound.sample) {
                start(effect, id: id, mix: sound.mix, on: &chip)
            }
        }
    }

    /// SD_Call starts a lasting sound once at full volume, and the same update sets its level.
    mutating func sustain(_ loops: [CombatLoop], assets: CombatAssets, on chip: inout some EffectPlayer) {
        for cue in lasting.subtracting(loops.map(\.cue)) {
            chip.release(cue.rawValue)
            lasting.remove(cue)
        }

        for loop in loops {
            let id = loop.cue.rawValue
            if lasting.insert(loop.cue).inserted, let effect = assets.cues[loop.cue] {
                start(effect, id: id, mix: CombatMix(attenuation: 0), on: &chip)
            }
            chip.update(id, mix: loop.mix, pitchChange: loop.pitchChange)
        }
    }

    /// A channel starts once. After that only its volume and pitch change until it stops.
    mutating func run(
        _ voices: [GasVoice], weapon next: Weapon, assets: CombatAssets, on chip: inout some EffectPlayer
    ) {
        if weapon != next { select(next, assets: assets, on: &chip) }

        let active = Set(voices.map(\.channel))
        for channel in motor.subtracting(active) {
            chip.release(channel.rawValue)
            motor.remove(channel)
        }

        for voice in voices {
            let id = voice.channel.rawValue
            if !motor.insert(voice.channel).inserted {
                chip.update(id, mix: voice.mix, pitchChange: voice.pitchChange)
            } else if let effect = voice.channel.effect(in: assets[next]) {
                start(effect, id: id, mix: voice.mix, on: &chip)
            }
        }
    }

    /// items/item_screens_3.c resets the gas tool when Harry takes another weapon. That also cuts off
    /// the sounds of the last weapon that have the notes of a motor.
    private mutating func select(_ next: Weapon, assets: CombatAssets, on chip: inout some EffectPlayer) {
        for channel in motor { chip.release(channel.rawValue) }
        motor = []

        if let weapon {
            for sample in [CombatSound.Sample.attack(weapon), .reload(weapon), .empty(weapon), .impact(weapon)] {
                guard let note = assets.effect(for: sample)?.note, Self.motorNotes.contains(note) else { continue }

                chip.release(sample.voiceID)
            }
        }
        weapon = next
    }

    private mutating func start(_ effect: SoundEffect, id: Int, mix: CombatMix, on chip: inout some EffectPlayer) {
        started.insert(id)
        chip.play(effect, id: id, mix: mix)
    }
}

private extension CombatAssets {
    func effect(for sample: CombatSound.Sample) -> SoundEffect? {
        switch sample {
        case .attack(let weapon): self[weapon].attack
        case .reload(let weapon): self[weapon].reload
        case .empty(let weapon): self[weapon].empty
        case .impact(let weapon): self[weapon].impact
        case .cue(let cue): cues[cue]
        case .stop: nil
        }
    }
}
