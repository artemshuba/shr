/// A flat piece of one picture that a scene draws over another one: the mouths and eyes of the visitors in the ending
/// of the lighthouse, and the letters of its names.
package struct PictureFace: Equatable, Sendable {
    package struct Corner: Equatable, Sendable {
        /// In pixels from the middle of a picture of 320 by 240, with Y down.
        package let point: SIMD2<Int>
        /// In texels of the picture.
        package let texel: SIMD2<Int>
    }

    /// The number of the file with the picture.
    package let file: Int
    /// The color of its light, of 128.
    package let light: SIMD3<Int>
    /// In the order of the chip: the last two follow the first two on the other side.
    package let corners: [Corner]
}
