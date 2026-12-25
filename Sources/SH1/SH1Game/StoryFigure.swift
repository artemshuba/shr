import SH1Assets
import SHCore
import simd

/// Somebody other than Harry whom a scene shows.
package struct StoryFigure: Sendable {
    package let model: CharacterModel
    package let position: SIMD3<Float>
    package let yaw: Float
    package let sample: PoseSample
    package let blend: PoseBlend
    /// The interchangeable parts of the model that show. Nil for the usual ones.
    package var hands: Set<Int>?
    package var look = BodyLook.solid
}
