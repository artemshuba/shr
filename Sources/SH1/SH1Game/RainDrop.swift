import simd

/// One raindrop on its way down, or what is left of it on the ground.
package enum RainDrop: Equatable, Sendable {
    /// A streak between the drop and where it was.
    case falling(from: SIMD3<Float>, to: SIMD3<Float>)
    /// A ring on the ground. The step runs from 2 to 16 and may lie between two pictures.
    case splash(at: SIMD3<Float>, step: Float)
}
