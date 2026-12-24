import simd

/// One piece of a broken window in this picture.
package struct GlassShard: Sendable {
    /// Upper left, upper right, lower left and lower right of its picture, on the map.
    package let corners: [SIMD3<Float>]
    /// The column and the row of its shape, of four each.
    package let cell: SIMD2<Int>
}
