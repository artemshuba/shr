/// Decides which display updates reach a simulation.
///
/// The first delta after a pause or a restart spans the idle time, so it is
/// dropped. A paused host can still draw, for example while a window resizes.
public struct UpdateGate: Sendable {
    public var isPaused = false {
        didSet {
            if isPaused != oldValue { restart() }
        }
    }
    private var dropsNext = true

    public init() {}

    /// Drops the next delta. Call this when updates resume after a gap.
    public mutating func restart() {
        dropsNext = true
    }

    /// Call once per display update. The simulation advances only on `true`.
    public mutating func admitsUpdate() -> Bool {
        guard !isPaused else { return false }

        defer { dropsNext = false }
        return !dropsNext
    }
}
