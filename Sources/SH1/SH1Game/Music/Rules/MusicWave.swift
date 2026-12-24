/// Lets a layer swell and fall while Harry stands still.
struct MusicWave: Sendable {
    /// The clock runs twelve times faster than the angle.
    private static let clockRate = 12

    private var clock = 0

    /// - Parameters:
    ///   - elapsed: Q12 seconds, zero during an event.
    ///   - base: Added to the sine, so that the wave stays above zero.
    /// - Returns: Q12, up to `base` + 4096.
    mutating func next(elapsed: Int, base: Int) -> Int {
        clock += elapsed
        return CombatAngles.sine(clock / Self.clockRate) + base
    }
}
