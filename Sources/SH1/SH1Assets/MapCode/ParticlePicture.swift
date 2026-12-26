import simd

/// The particles that the functions of a map draw themselves in one picture. The axes are those of the renderer.
package struct ParticlePicture: Sendable {
    /// One picture on four corners, in the order of a `POLY_FT4`.
    package struct Packet: Sendable {
        package let sheet: ParticleSheets.Sheet
        /// Whether it is taken out of what is behind it. Otherwise it is added.
        package let subtracts: Bool
        package let corners: [Corner]
    }

    package struct Corner: Sendable {
        /// On the map, in metres.
        package let place: SIMD3<Float>
        /// How far from there it is on the screen, to the right and up. Metres at the distance of the place
        package let offset: SIMD2<Float>
        package let texel: SIMD2<Float>
        /// Where 128 keeps the color of the picture.
        package let light: SIMD3<Float>
    }

    /// One picture of FIRE.TIM on four corners.
    package struct Flame: Sendable {
        /// A flame adds a quarter of its color to what is behind it, and a spark takes the mean of both.
        package let isSpark: Bool
        /// The texels are those of the texture page.
        package let corners: [Corner]
    }

    package internal(set) var packets = [Packet]()
    package internal(set) var flames = [Flame]()
    /// The faces of the water that a scene throws up, four corners each. They have no picture, and their light is added
    /// to what is behind them.
    package internal(set) var spray = [[Corner]]()

    package init() {}
}
