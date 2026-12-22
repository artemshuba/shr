/// One accumulator per world. Every system consumes the same fixed steps.
/// Scripted sequences can use elapsed time without queuing a catch-up burst.
public struct SimulationClock: Sendable {
    public let step: Double
    private let maxFrame: Double
    private var remainder = 0.0
    public private(set) var elapsed = 0.0
    public var fraction: Float { Float(max(0, min(1, remainder / step))) }

    public init(hz: Int, maxFrame: Double = 0.1) {
        precondition(hz > 0 && maxFrame.isFinite && maxFrame > 0)
        step = 1 / Double(hz)
        self.maxFrame = maxFrame
    }

    public mutating func advance(_ seconds: Double) -> Double {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        let delta = min(seconds, maxFrame)
        elapsed += delta
        return delta
    }

    public mutating func steps(for delta: Double) -> Int {
        guard delta.isFinite, delta > 0 else { return 0 }
        remainder += min(delta, maxFrame)
        let count = Int((remainder + 1e-10) / step)
        remainder -= Double(count) * step
        return count
    }
}
