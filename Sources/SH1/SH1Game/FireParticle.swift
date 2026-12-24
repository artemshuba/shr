import simd

/// A flame or a spark over a burning pit: entry 8 or 11 of `g_Particle_Buffer`.
package struct FireParticle: Sendable {
    /// Which picture of FIRE.TIM it shows.
    package enum Shape: Equatable, Sendable {
        /// One of the three flames.
        case flame(Int)
        case spark
    }

    package let shape: Shape
    /// In the scene, in metres.
    package let position: SIMD3<Float>
    /// The color of the sprite, in 1/128 of its picture.
    package let tint: SIMD3<Int>
}
