import SH1Assets

/// Starts, changes and stops effects: the ``SoundChip`` itself, or ``ChipCommands`` that reach it later.
package protocol EffectPlayer {
    /// - Parameter id: Names the effect for ``update(_:mix:pitchChange:)`` and ``release(_:)``.
    mutating func play(_ effect: SoundEffect, id: Int?, mix: CombatMix)
    /// - Parameter pitchChange: Added to the pitch at the start, in units of 1/4096 of 44.1 kHz.
    mutating func update(_ id: Int, mix: CombatMix, pitchChange: Int)
    /// Lets an effect fade out as its envelope says.
    mutating func release(_ id: Int)
}

extension EffectPlayer {
    package mutating func update(_ id: Int, mix: CombatMix) {
        update(id, mix: mix, pitchChange: 0)
    }
}

extension SoundChip: EffectPlayer {
    package mutating func play(_ effect: SoundEffect, id: Int?, mix: CombatMix) {
        perform(.play(effect, id: id, mix: mix, slot: nil))
    }

    package mutating func update(_ id: Int, mix: CombatMix, pitchChange: Int) {
        perform(.update(id, mix: mix, pitchChange: pitchChange, slot: nil))
    }
}
