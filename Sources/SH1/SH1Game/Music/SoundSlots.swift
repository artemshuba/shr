import SH1Assets

/// Shares a fixed set of places among the sounds that the game puts into the world.
///
/// The sound that a slot had must have died away before another one gets it, because the system moves a
/// source smoothly and a listener would hear the old sound fly over. With no slot left, a sound keeps the
/// left and right volumes of the original.
package struct SoundSlots: Sendable {
    private struct Slot {
        /// The effect whose updates move the slot.
        var owner: Int?
        /// The last batch of commands that gave the slot away.
        var batch = 0
        var quietSince = -Double.infinity
    }

    /// The 24 voices of the chip and a few more, so that a new sound finds one that rested.
    package static let count = 32
    /// Seconds a slot stays silent before its next sound.
    static let rest = 0.1

    private var slots = [Slot](repeating: Slot(), count: count)

    package init() {}

    /// Takes the state of the chip.
    /// - Parameters:
    ///   - sounding: ``SoundChip/soundingSlots``.
    ///   - completed: The last batch of commands that `sounding` includes.
    ///   - time: Seconds on any clock that does not go back.
    package mutating func refresh(sounding: UInt32, completed: Int, at time: Double) {
        for index in slots.indices where slots[index].batch > completed || sounding & 1 << UInt32(index) != 0 {
            slots[index].quietSince = time
        }
    }

    /// Gives a slot to each command whose sound has a place in the world.
    /// - Parameter batch: A number that grows with each call.
    /// - Returns: The commands, and where the slots they use have to be.
    package mutating func place(
        _ commands: [ChipCommand], batch: Int, at time: Double
    ) -> (commands: [ChipCommand], places: [Int: SIMD3<Float>]) {
        var places = [Int: SIMD3<Float>]()
        let placed = commands.map { command -> ChipCommand in
            switch command {
            case .song, .mono, .master: return command
            case .play(let effect, let id, let mix, _):
                disown(id)
                let slot = mix.source.flatMap { _ in take(for: id, batch: batch, at: time) }
                if let slot { places[slot] = mix.source }
                return .play(effect, id: id, mix: mix, slot: slot)
            case .update(let id, let mix, let pitchChange, _):
                let slot = mix.source.flatMap { _ in
                    slots.firstIndex { $0.owner == id } ?? take(for: id, batch: batch, at: time)
                }
                if let slot { places[slot] = mix.source }
                return .update(id, mix: mix, pitchChange: pitchChange, slot: slot)
            case .release(let id):
                disown(id)
                return command
            }
        }
        return (placed, places)
    }

    /// The slot that has been silent the longest.
    private mutating func take(for id: Int?, batch: Int, at time: Double) -> Int? {
        let rested = slots.indices.filter { time - slots[$0].quietSince >= Self.rest }
        guard let slot = rested.min(by: { slots[$0].quietSince < slots[$1].quietSince }) else { return nil }

        slots[slot] = Slot(owner: id, batch: batch, quietSince: time)
        return slot
    }

    /// The sound rings out where it is.
    private mutating func disown(_ id: Int?) {
        guard let id else { return }

        for index in slots.indices where slots[index].owner == id { slots[index].owner = nil }
    }
}
