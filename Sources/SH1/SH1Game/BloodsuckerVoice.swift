/// The two lasting sounds of the storeroom. Only the first worm makes them. Levels are Q12.
struct BloodsuckerVoice: Sendable {
    /// What one update asks of the second sound.
    enum Request: Equatable, Sendable {
        case play(volume: Int)
        /// The level still falls, but the voice keeps the last volume and balance that it got.
        case keep
        case stop
    }

    private static let full = 4096
    /// A level counts in steps of 1/128. `Q8`
    private static let volumeShift = 5

    /// timer_EC, the level of sound 1525. It moves to its goal by half a unit in a second.
    private(set) var hum = 0
    /// timer_F4, the level of sound 1527. It rises and falls by two units in a second.
    private(set) var gurgle = 0
    private(set) var gurgles = false

    /// A menu has stopped both sounds. The second one waits until it is wanted again.
    mutating func interrupt() { gurgles = false }

    /// Returns the volume of the hum and moves its level afterwards.
    mutating func hum(toward goal: Int, delta: Int) -> Int {
        let volume = hum >> Self.volumeShift, step = delta >> 1
        hum = hum < goal ? min(goal, hum + step) : max(goal, hum - step)
        return volume
    }

    /// Moves the level of the second sound first. Nil while it is silent.
    mutating func gurgle(_ wanted: Bool, delta: Int) -> Request? {
        if wanted {
            gurgles = true
            gurgle = min(Self.full, gurgle + delta * 2)
            return .play(volume: gurgle >> Self.volumeShift)
        }
        guard gurgles else { return nil }

        gurgle -= delta * 2
        guard gurgle < 0 else { return .keep }

        gurgle = 0
        gurgles = false
        return .stop
    }
}
