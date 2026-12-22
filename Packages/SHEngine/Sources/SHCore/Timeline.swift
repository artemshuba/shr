/// Piecewise playback rates for a scripted sequence. The last key can
/// hold while the dialogue and the rest of the world keep running.
public struct Timeline: Sendable {
    public struct Segment: Sendable {
        let start: Double
        let firstFrame: Double
        let rate: Double

        public init(start: Double, firstFrame: Double, rate: Double) {
            self.start = start
            self.firstFrame = firstFrame
            self.rate = rate
        }
    }

    private let segments: [Segment]
    private let lastFrame: Float
    private let duration: Double
    public private(set) var time: Double = 0

    public init(segments: [Segment], lastFrame: Int, duration: Double) {
        precondition(segments.first?.start == 0 && duration > 0 && lastFrame >= 0)
        precondition(zip(segments, segments.dropFirst()).allSatisfy { $0.start < $1.start })
        self.segments = segments
        self.lastFrame = Float(lastFrame)
        self.duration = duration
    }

    public var frame: Float {
        let segment = segments.last { $0.start <= time } ?? segments[0]
        return min(lastFrame, Float(segment.firstFrame + (time - segment.start) * segment.rate))
    }

    public mutating func advance(_ seconds: Double) -> Bool {
        if seconds.isFinite && seconds > 0 { time = min(duration, time + seconds) }
        return time >= duration
    }
}
