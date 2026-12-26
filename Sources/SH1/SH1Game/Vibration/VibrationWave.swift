/// What a script tells one motor to do over time, `VibScript_Handler_Waveform`. Times are ticks of ``Vibration``.
struct VibrationWave: Sendable {
    enum Motor: Sendable { case small, large }

    /// A byte of a sample stands in the highest byte of the number that the original works with.
    private static let sampleShift = 24
    private static let limit = UInt64(UInt32.max)

    let motor: Motor
    let duration: Int
    private let ticksPerSample: Int
    private let samples: [UInt8]
    /// Whether a sample goes over into the next one.
    private let isSmooth: Bool

    /// For the large motor. After the samples it stands still.
    init(_ samples: [UInt8], ticksPerSample: Int, duration: Int, isSmooth: Bool = false) {
        motor = .large
        self.samples = samples
        self.ticksPerSample = ticksPerSample
        self.duration = duration
        self.isSmooth = isSmooth
    }

    /// For the small motor.
    ///
    /// - Parameter beats: The samples that it runs in.
    init(beats: Set<Int>, ticksPerSample: Int, duration: Int) {
        motor = .small
        samples = (0..<duration / ticksPerSample).map { beats.contains($0) ? 1 : 0 }
        self.ticksPerSample = ticksPerSample
        self.duration = duration
        isSmooth = false
    }

    /// - Parameter strength: 128 leaves the samples as they are.
    func output(at time: Int, strength: Int) -> Int {
        let index = time / ticksPerSample, step = isSmooth ? time % ticksPerSample : 0
        // Shares of 32 bits, as the original counts. A whole one only fits without a sign.
        let share = (Self.limit / UInt64(ticksPerSample) + 1) * UInt64(step)
        let level = (sample(index) * (Self.limit + 1 - share)) >> 32 + (sample(index + 1) * share) >> 32
        return Int(min((level * UInt64(strength)) >> 7, Self.limit))
    }

    private func sample(_ index: Int) -> UInt64 {
        guard samples.indices.contains(index) else { return 0 }

        return switch motor {
        case .small: samples[index] == 0 ? 0 : Self.limit
        case .large: UInt64(samples[index]) << Self.sampleShift
        }
    }
}
