/// `s_CollisionSurface`: what a function of a map hears about the floor at a place.
package struct ProgramFloor: Equatable, Sendable {
    /// `e_FloorType` takes the lowest bits of ``answer``. Each gradient takes the next ones, and the height the rest.
    private static let kindBits = 8, slopeBits = 16

    /// Q12, with Y down.
    package let height: Int
    /// A value of `e_FloorType`.
    package let kind: Int
    /// `slopeGradientX` and `slopeGradientZ`, which slow Harry down on stairs.
    package let slope: SIMD2<Int>

    /// All in the one number that answers a request.
    package var answer: Int {
        let mask = 1 << Self.slopeBits - 1
        let ground = (height << Self.slopeBits | slope.x & mask) << Self.slopeBits | slope.y & mask
        return ground << Self.kindBits | kind
    }

    package init(height: Int, kind: Int, slope: SIMD2<Int> = .zero) {
        self.height = height
        self.kind = kind
        self.slope = slope
    }

    package init(answer: Int) {
        let ground = answer >> Self.kindBits
        self.init(
            height: ground >> (2 * Self.slopeBits), kind: answer & (1 << Self.kindBits - 1),
            slope: [
                Int(Int16(truncatingIfNeeded: ground >> Self.slopeBits)), Int(Int16(truncatingIfNeeded: ground)),
            ])
    }
}
