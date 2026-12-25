import SHCore
import SH1Assets

/// An enemy's model and pose for one displayed frame. Most poses are already
/// in world space and leave the placement at zero.
package struct EnemyFigure {
    package let model: CharacterModel
    package let pose: CharacterPose
    package let position: SIMD3<Float>
    package let yaw, height: Float
    /// How much of the light on a body that covers nothing is gone, from 0 to 1.
    package let fade: Float
    package let look: BodyLook

    init(
        model: CharacterModel, pose: CharacterPose, position: SIMD3<Float> = .zero, yaw: Float = 0,
        height: Float = 0, fade: Float = 0, look: BodyLook = .solid
    ) {
        self.model = model
        self.pose = pose
        self.position = position
        self.yaw = yaw
        self.height = height
        self.fade = fade
        self.look = look
    }
}
