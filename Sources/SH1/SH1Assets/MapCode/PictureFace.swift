/// A flat piece of one picture that a scene draws over another one: the mouths and eyes of the visitors in the ending
/// of the lighthouse and the letters of its names, the plates of the door in the hospital, and the pressed button of the
/// panels in nowhere.
package struct PictureFace: Equatable, Sendable {
    /// What it does to the picture under it.
    package enum Blend: Sendable { case covers, averages, adds, subtracts }

    package struct Corner: Equatable, Sendable {
        /// In pixels from the middle of a picture of 320 by 240, with Y down.
        package let point: SIMD2<Int>
        /// In texels of the picture.
        package let texel: SIMD2<Int>
    }

    /// The number of the file with the picture.
    package let file: Int
    /// Which of the palettes of the file it has.
    package let palette: Int
    /// The color of its light, of 128.
    package let light: SIMD3<Int>
    package let blend: Blend
    /// In the order of the chip: the last two follow the first two on the other side.
    package let corners: [Corner]

    package init(file: Int, palette: Int = 0, light: SIMD3<Int>, blend: Blend = .covers, corners: [Corner]) {
        self.file = file
        self.palette = palette
        self.light = light
        self.blend = blend
        self.corners = corners
    }
}
