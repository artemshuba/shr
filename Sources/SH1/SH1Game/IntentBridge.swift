/// Keeps the last direction for a moment, so that a stick thrown from one side to the
/// other does not stop Harry while it crosses the center.
struct IntentBridge: Sendable {
    /// Seconds.
    private static let span: Float = 0.08

    private var last: MoveIntent?
    private var gap: Float = 0

    mutating func update(_ intent: MoveIntent?, seconds dt: Float) -> MoveIntent? {
        if let intent {
            last = intent
            gap = 0
            return intent
        }

        gap += dt
        if gap > Self.span { last = nil }
        return last
    }
}
