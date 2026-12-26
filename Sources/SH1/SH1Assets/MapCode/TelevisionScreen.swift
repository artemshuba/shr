import simd

/// The picture on one television of the mall, func_800D88C8. It takes no light and covers what is behind it.
package struct TelevisionScreen: Equatable, Sendable {
    package struct Corner: Equatable, Sendable {
        /// On the map in metres, on the axes of the renderer.
        package let place: SIMD3<Float>
        /// In the image of ``TelevisionSheets``.
        package let texel: SIMD2<Float>
    }

    /// In the order of a `POLY_FT4`.
    package let corners: [Corner]
    /// Where 128 keeps the brightness of the picture. It flickers.
    package let light: Int
}
