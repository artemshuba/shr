/// The colors that `{C}` picks in a map message, by their numbers.
package enum TextColor: Int, Sendable {
    case gold, black, green, mint, red, darkGreen, gray, white

    /// Text of this value keeps the shades of the font.
    private static let neutral: Float = 128

    /// The factors of red, green and blue.
    package var factors: SIMD3<Float> {
        let color: SIMD3<Float> =
            switch self {
            case .gold: [160, 128, 64]
            case .black: [32, 32, 32]
            case .green, .darkGreen: [24, 128, 40]
            case .mint: [8, 184, 96]
            case .red: [128, 0, 0]
            case .gray: [100, 100, 100]
            case .white: [128, 128, 128]
            }
        return color / Self.neutral
    }
}
