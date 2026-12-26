import SH1Assets

/// Something the game asks of the ``SoundChip``, which runs on another thread.
package enum ChipCommand: Sendable {
    /// The volumes of a song. The first mix starts it, and nil ends it.
    case song(MusicMix?)
    case play(SoundEffect, id: Int?, mix: CombatMix, slot: Int?)
    case update(Int, mix: CombatMix, pitchChange: Int, slot: Int?)
    case release(Int)
    /// Whether both sides sound the same from now on.
    case mono(Bool)
    /// How loud everything is, up to ``MasterVolume/full``.
    case master(Int)
}

extension SoundChip {
    package mutating func perform(_ command: ChipCommand) {
        switch command {
        case .song(let mix): apply(mix)
        case .play(let effect, let id, let mix, let slot):
            play(effect, id: id, left: mix.left, right: mix.right, fine: mix.fine, slot: slot)
        case .update(let id, let mix, let pitchChange, let slot):
            update(id, left: mix.left, right: mix.right, pitchChange: pitchChange, slot: slot)
        case .release(let id): release(id)
        case .mono(let isMono): setMono(isMono)
        case .master(let level): master = level
        }
    }
}
