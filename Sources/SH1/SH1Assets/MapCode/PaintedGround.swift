import simd

/// A net of faces that a function of a map lays over the ground. The axes are those of the renderer.
package struct PaintedGround: Sendable {
    package enum Look: Sendable {
        /// The sign that shines on the lighthouse, func_800D2364 of MAP6_S02.
        case light
        /// The ground that changes under Harry as he comes back to the resort, func_800EC4B4 of MAP6_S00.
        case changing
    }

    package struct Corner: Sendable {
        /// On the map, in metres.
        package let place: SIMD3<Float>
        /// In the image of ``PaintedGroundSheet``.
        package let texel: SIMD2<Float>
        /// How strong it is, where 1 keeps the color of the picture. The lamp shines on that of a changing ground.
        package let light: Float
    }

    package struct Face: Sendable {
        /// In the order of a `POLY_GT4`.
        package let corners: [Corner]
        /// Whether it hides what is behind it. Otherwise it is added.
        package let covers: Bool
    }

    package let look: Look
    /// From the back to the front.
    package let faces: [Face]
}
