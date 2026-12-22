/// Two source keys and the elapsed fraction of their interval.
public struct PoseSample: Equatable, Sendable {
    public let frame: Int
    public let next: Int
    public let fraction: Float

    public init(frame: Int) {
        self.init(frame: frame, next: frame, fraction: 0)
    }

    public init(frame: Int, next: Int, fraction: Float) {
        self.frame = frame
        self.next = next
        self.fraction = fraction
    }
}

/// Keeps fractional source time even when interpolation is turned off.
public struct PlaybackCursor: Sendable {
    public private(set) var frame: Int
    private var fraction = 0.0

    public init(frame: Int) { self.frame = frame }

    public mutating func advance(seconds: Double, rate: Double, range: ClosedRange<Int>) {
        let delta = seconds * rate
        guard delta.isFinite, delta > 0 else { return }
        let length = Double(range.count)
        let offset = Double(frame - range.lowerBound) + fraction
        let wrapped = (offset + delta).truncatingRemainder(dividingBy: length)
        frame = range.lowerBound + Int(wrapped)
        fraction = wrapped - wrapped.rounded(.down)
    }

    public func sample(range: ClosedRange<Int>, smooth: Bool, loopBlend: Bool) -> PoseSample {
        guard smooth, fraction > 0, range.count > 1 else { return PoseSample(frame: frame) }
        // Only a named loop has a known seam. The two ends of a whole ANM bank
        // may represent unrelated actions.
        if frame == range.upperBound && !loopBlend { return PoseSample(frame: frame) }
        let next = frame == range.upperBound ? range.lowerBound : frame + 1
        return PoseSample(frame: frame, next: next, fraction: Float(fraction))
    }
}

/// Blend from a frozen local pose while the new clip keeps playing.
public struct PoseBlend: Sendable {
    public private(set) var previous: PoseSample?
    public private(set) var weight: Float

    public init(from previous: PoseSample? = nil, weight: Float = 1) {
        self.previous = previous
        self.weight = weight
    }

    public mutating func advance(by delta: Float) {
        weight = min(1, weight + delta)
        if weight == 1 { previous = nil }
    }
}
