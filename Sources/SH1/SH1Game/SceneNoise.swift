import SH1Assets
import simd

/// A sound that a scene makes, before it is mixed for the listener.
struct SceneNoise: Sendable {
    enum Source: Sendable {
        case sound(StorySounds.Cue)
        /// A step on whatever is under the feet.
        case harryStep, cybilStep
    }

    let source: Source
    let position: SIMD3<Float>
    /// Q8 at the source.
    let volume: Int
    /// Whether the distance takes away from it.
    var fades = true
}
