import simd

/// A flat piece of light or darkness that a function of the amusement park draws over the picture: the glow of the
/// Flauros, the light that falls together above the carousel, and the blue shade of the rescue.
package struct ScreenShape: Equatable, Sendable {
    package struct Corner: Equatable, Sendable {
        /// In pixels from the middle of the screen, with Y down.
        package let point: SIMD2<Int>
        /// 8 bits for each channel
        package let color: SIMD3<Int>
    }

    /// In the order of the chip: the last two follow the first two on the other side.
    package let corners: [Corner]
    /// Whether it takes its color out of the picture instead of adding it.
    package let subtracts: Bool
    /// How far away the shape hides behind the world, in metres. Zero covers everything.
    package let depth: Float
    /// Whether the chip draws it after what the brightness screen adds, so that it can take that out too.
    package let isLast: Bool
}
