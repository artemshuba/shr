import SH1Assets

/// The place of one track in its events, `SMF` in EUR libsd/libsd.h.
///
/// Each track keeps its own tempo counter. The tracks drift apart by an interrupt now and
/// then, because a tempo change reaches the later tracks one interrupt sooner.
struct MusicTrackCursor: Sendable {
    /// Where a loop returns to. The channel and tempo counter are not part of it.
    private struct Mark {
        let next, wait: Int
    }

    /// `midi_file_out` starts every track at this tempo and with the counter at the same value.
    private static let initialTempo = 104
    private static let step = 256

    private(set) var next = 0
    var tempo = initialTempo
    var channel = 0
    private var tempoCounter = initialTempo
    private var wait: Int
    private var mark: Mark?

    init(_ events: [MusicEvent]) {
        wait = events.first?.wait ?? 0
    }

    /// Counts one interrupt. Returns true when it completes a step with events to play.
    mutating func advance(in events: [MusicEvent]) -> Bool {
        guard next < events.count else { return false }

        tempoCounter += tempo
        guard tempoCounter >= Self.step else { return false }

        tempoCounter %= Self.step
        guard wait == 0 else {
            wait -= 1
            return false
        }
        return true
    }

    /// Moves past the current event. Returns true if the next one belongs to the same step.
    mutating func proceed(in events: [MusicEvent]) -> Bool {
        next += 1
        guard next < events.count else { return false }

        wait = events[next].wait
        guard wait == 0 else {
            // The step that has just played counts towards the wait.
            wait -= 1
            return false
        }
        return true
    }

    mutating func markLoop() {
        mark = Mark(next: next, wait: wait)
    }

    mutating func returnToLoop() {
        guard let mark else { return }

        next = mark.next
        wait = mark.wait
    }
}
