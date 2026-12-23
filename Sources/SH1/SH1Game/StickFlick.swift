/// Turns a sideways push of a stick into one step. The next one needs the stick to come back first.
package struct StickFlick: Sendable {
    private static let push: Float = 0.6
    private static let rest: Float = 0.3

    private var isReady = true

    package init() {}

    /// Returns 1 for a push to the right, -1 to the left and nil otherwise.
    package mutating func update(_ stick: SIMD2<Float>) -> Int? {
        let travel = abs(stick.x)
        if travel < Self.rest { isReady = true }
        guard isReady, travel >= Self.push, travel > abs(stick.y) else { return nil }

        isReady = false
        return stick.x > 0 ? 1 : -1
    }
}
