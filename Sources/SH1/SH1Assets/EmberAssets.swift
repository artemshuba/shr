import Foundation

/// The light at the end of MAP7_S03 that lies on a grid over the screen, above all the embers that burst out of the
/// ground, and the star that shines far away.
package struct EmberAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `D_800EB010`
        static let beamColors = 0x2195c
        /// `D_800EB410`
        static let splashColors = 0x21d5c
        /// `D_800EB810`
        static let reach = 0x2215c
        /// `D_800EB814`
        static let colors = 0x22160
        /// `D_800EBC18`
        static let starColors = 0x22564
        /// `D_800EC018`
        static let stars = 0x22964
    }

    private static let levels = 256, starCount = 3, vectorSize = 16

    /// How far from its middle a burst begins, Q12 metres.
    package let reach: Int
    /// The colors of the embers by their light.
    package let colors: [SIMD3<UInt8>]
    /// The same for the light that goes from Dahlia to Cybil and for what splashes out of the bottle.
    package let beamColors, splashColors: [SIMD3<UInt8>]
    /// The colors of the disc of the star, up to the one in its middle.
    package let starColors: [SIMD3<UInt8>]
    /// Where the star is in each part of the scene, native Q8.
    package let stars: [SIMD3<Int>]

    /// - Parameter map: MAP7_S03.BIN.
    init(_ map: Data) throws {
        try map.check(Offset.stars, Self.starCount * Self.vectorSize)
        func colors(at start: Int) -> [SIMD3<UInt8>] {
            (0..<Self.levels).map { level in
                let color = map.u32(start + level * 4)
                return SIMD3(UInt8(color & 255), UInt8(color >> 8 & 255), UInt8(color >> 16 & 255))
            }
        }

        reach = map.i32(Offset.reach)
        self.colors = colors(at: Offset.colors)
        beamColors = colors(at: Offset.beamColors)
        splashColors = colors(at: Offset.splashColors)
        starColors = colors(at: Offset.starColors)
        stars = (0..<Self.starCount).map { index in
            let start = Offset.stars + index * Self.vectorSize
            return SIMD3(map.i32(start), map.i32(start + 4), map.i32(start + 8))
        }
        guard reach == 4096, stars[0] == [40960, -256, -17920],
            [self.colors, beamColors, splashColors, starColors].allSatisfy({ $0.first == .zero })
        else { throw FormatError("Unexpected embers in MAP7_S03.") }
    }
}
