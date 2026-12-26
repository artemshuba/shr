import simd

/// One raindrop on its way down, or what is left of it on the ground.
package enum RainDrop: Equatable, Sendable {
    /// A streak between the drop and where it was.
    case falling(from: SIMD3<Float>, to: SIMD3<Float>)
    /// The same, taken away from the picture behind it instead of added to it.
    case darkFalling(from: SIMD3<Float>, to: SIMD3<Float>)
    /// A ring on the ground. The step runs from 2 to 16 and may lie between two pictures.
    case splash(at: SIMD3<Float>, step: Float)
    /// A dark spot on the water. The step runs from 2 to 24 and may lie between two pictures.
    case ripple(at: SIMD3<Float>, step: Float)
    /// What runs down a wet surface. The step runs from 2 to 48.
    case streak(from: SIMD3<Float>, to: SIMD3<Float>, step: Int)
}
