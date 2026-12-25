import SH1Game

/// The bars of color behind the words of the inventory and of the results.
extension ScreenCanvas {
    /// The rows of each half.
    private static let barHalf = 6

    /// The color of a bar, which tells the difficulty.
    ///
    /// - Parameter pulse: From 0 to 63 for a bar that is selected.
    static func barColor(_ difficulty: CombatDifficulty, pulse: Int?) -> SIMD3<Float> {
        /// Bright in the middle of the bar, and what changes with the pulse.
        let main: Float = 192, second: Float = 128
        let rising = pulse.map { Float($0 * 3) } ?? 0, falling = pulse.map { Float($0) + second } ?? second
        return switch difficulty {
        case .easy: [falling, main, rising]
        case .normal: [rising, falling, main]
        case .hard: [falling, rising, main]
        }
    }

    /// Two halves of six rows, black at the outer edges.
    mutating func bar(columns: (Float, Float), top: Int, _ color: SIMD3<Float>) {
        let middle = top + Self.barHalf
        fade(from: middle, to: top, columns: columns, color)
        fade(from: middle, to: middle + Self.barHalf, columns: columns, color)
    }

    /// A color that gets black towards the second row.
    mutating func fade(
        from start: Int, to end: Int, columns: (Float, Float), _ color: SIMD3<Float>, blend: Blend = .opaque
    ) {
        quad(
            [
                Corner(point: [columns.0, Float(start)], color: color),
                Corner(point: [columns.0, Float(end)], color: .zero),
                Corner(point: [columns.1, Float(start)], color: color),
                Corner(point: [columns.1, Float(end)], color: .zero),
            ], blend: blend)
    }
}
