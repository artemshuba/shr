import SH1Assets
import SH1Game
import Synchronization

/// The sound chip of a location, between the game and the audio thread.
///
/// The audio thread never waits. The game leaves its commands in an inbox, and a block of sound takes those that are due.
final class ChipPlayer: Sendable {
    /// What the audio thread has told the game.
    struct Progress {
        /// ``SoundChip/soundingSlots`` after the last block.
        let soundingSlots: UInt32
        /// The last batch of commands in it.
        let batch: Int
    }

    /// The commands of one update of the game.
    private struct Batch {
        let number: Int
        let commands: [ChipCommand]
        /// Frames to wait from the first block that sees the batch.
        let hold: Int
        /// The frame from which the batch may play. Nil until a block has seen it.
        var due: Int?
    }

    private struct Inbox {
        var batches = [Batch]()
        /// The first batch that the chip does not have yet. Those before it stay until the game clears them, so that
        /// nothing is freed on the audio thread.
        var next = 0
        var lastNumber = 0
        /// Commands since the audio thread last emptied the inbox.
        var waiting = 0
    }

    private struct State {
        var chip: SoundChip
        /// Frames rendered so far.
        var frame = 0
        /// The number of the last batch that the chip has.
        var batch = 0
    }

    private static let fullScale: Float = 32768
    /// Commands that may wait for a device. With more, the game hands them to the chip itself.
    private static let longestInbox = 1024

    private let songs: [MapMusic]
    private let state: Mutex<State>
    private let inbox = Mutex(Inbox())
    private let soundingSlots = Atomic<UInt32>(0)
    private let completedBatch = Atomic<Int>(0)

    var progress: Progress {
        // The slots are written first, so they are at least as new as the batch.
        let batch = completedBatch.load(ordering: .acquiring)
        return Progress(soundingSlots: soundingSlots.load(ordering: .relaxed), batch: batch)
    }
    /// The number that the next call of ``send(_:hold:)`` gives its commands.
    var nextBatch: Int { inbox.withLock { $0.lastNumber + 1 } }

    /// - Parameters:
    ///   - songs: Those of one map. There is at least one.
    ///   - chip: Nil for a silent one.
    init(_ songs: [MapMusic], chip: SoundChip? = nil) {
        self.songs = songs
        state = Mutex(State(chip: chip ?? SoundChip(songs)))
    }

    /// Leaves commands for the audio thread, which keeps their order.
    /// - Parameter hold: Frames they wait at least. Commands sent later wait for them.
    func send(_ commands: [ChipCommand], hold: Int = 0) {
        let waiting = inbox.withLock { inbox in
            inbox.batches.removeFirst(inbox.next)
            inbox.next = 0
            inbox.lastNumber += 1
            inbox.batches.append(Batch(number: inbox.lastNumber, commands: commands, hold: hold))
            inbox.waiting += commands.count
            return inbox.waiting
        }
        guard waiting > Self.longestInbox else { return }

        state.withLock { performAll(on: &$0) }
    }

    /// The chip for the next map, if its song is the one that sounds here. Commands that wait go to the chip first.
    func continued(with songs: [MapMusic], mix: MusicMix?) -> SoundChip? {
        state.withLock { state in
            performAll(on: &state)
            return state.chip.continued(with: songs, mix: mix)
        }
    }

    /// Silences everything at once and forgets the commands that wait. The songs start over.
    func rewind() {
        let chip = SoundChip(songs)
        // The old chip is freed after the lock.
        _ = state.withLock { state in
            let old = state.chip
            state.chip = chip
            inbox.withLock { inbox in
                inbox.batches.removeAll()
                inbox.next = 0
                inbox.waiting = 0
                state.batch = inbox.lastNumber
            }
            publish(state)
            return old
        }
    }

    private func performAll(on state: inout State) {
        inbox.withLock { perform(&$0, on: &state, all: true) }
        publish(state)
    }

    // MARK: - Audio thread

    /// Renders every sound to the sides. Leaves silence in the rare block during which the game rewinds the chip.
    func render(left: UnsafeMutableBufferPointer<Float>, right: UnsafeMutableBufferPointer<Float>) {
        let isRendered: Void? = state.withLockIfAvailable { state in
            receive(&state)
            state.frame += left.count
            for frame in left.indices {
                let sample = state.chip.next()
                left[frame] = Float(sample.left) / Self.fullScale
                right[frame] = Float(sample.right) / Self.fullScale
            }
            publish(state)
        }
        guard isRendered == nil else { return }

        left.update(repeating: 0)
        right.update(repeating: 0)
    }

    /// Renders the sounds that have a slot on their own, and the rest to the sides.
    /// - Parameters:
    ///   - left: Zeros, as `right` and the slots.
    ///   - slot: The samples of a slot.
    func render(
        left: UnsafeMutableBufferPointer<Float>, right: UnsafeMutableBufferPointer<Float>,
        slot: (Int) -> UnsafeMutableBufferPointer<Float>
    ) {
        state.withLockIfAvailable { state in
            receive(&state)
            state.frame += left.count
            for frame in left.indices {
                let sample = state.chip.next { index, value in slot(index)[frame] += Float(value) / Self.fullScale }
                left[frame] = Float(sample.left) / Self.fullScale
                right[frame] = Float(sample.right) / Self.fullScale
            }
            publish(state)
        }
    }

    /// If the game is writing at this moment, the next block gets the commands.
    private func receive(_ state: inout State) {
        _ = inbox.withLockIfAvailable { perform(&$0, on: &state, all: false) }
    }

    /// Gives the chip the batches that are due.
    /// - Parameter all: Also those that should wait longer.
    private func perform(_ inbox: inout Inbox, on state: inout State, all: Bool) {
        for index in inbox.next..<inbox.batches.count where inbox.batches[index].due == nil {
            inbox.batches[index].due = state.frame + inbox.batches[index].hold
        }
        while inbox.next < inbox.batches.count {
            let batch = inbox.batches[inbox.next]
            guard all || batch.due.map({ $0 <= state.frame }) == true else { return }

            for command in batch.commands { state.chip.perform(command) }
            state.batch = batch.number
            inbox.next += 1
        }
        inbox.waiting = 0
    }

    private func publish(_ state: State) {
        soundingSlots.store(state.chip.soundingSlots, ordering: .relaxed)
        completedBatch.store(state.batch, ordering: .releasing)
    }
}
