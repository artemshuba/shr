import SH1Assets

/// The commands of one update of the game, in their order.
package struct ChipCommands: EffectPlayer, Sendable {
    package private(set) var list = [ChipCommand]()

    package init() {}

    package mutating func apply(_ mix: MusicMix?) {
        list.append(.song(mix))
    }

    package mutating func play(_ effect: SoundEffect, id: Int?, mix: CombatMix) {
        list.append(.play(effect, id: id, mix: mix, slot: nil))
    }

    package mutating func update(_ id: Int, mix: CombatMix, pitchChange: Int) {
        list.append(.update(id, mix: mix, pitchChange: pitchChange, slot: nil))
    }

    package mutating func release(_ id: Int) {
        list.append(.release(id))
    }
}
