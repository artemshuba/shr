import simd

/// Somebody besides Harry and the enemies whom the functions of a map bring and move, such as the cat of the school.
package struct ProgramActor: Sendable, Equatable {
    /// What Anim_BonesUpdate has got: a pose between two keys.
    package struct Pose: Sendable, Equatable {
        package let from, to: Int
        /// The share of ``to``, from 0 to 1.
        package let share: Float
    }

    /// The place among the characters of the world.
    package let slot: Int
    /// `e_CharaId`
    package let character: Int
    /// In metres on the axes of the renderer.
    package let position: SIMD3<Float>
    /// In units of the original, with 4096 to a turn.
    package let yaw: Int
    /// The same around the other two axes of the body.
    package let pitch, roll: Int
    /// Q12
    package let health: Int
    package let isVisible: Bool
    package let pose: Pose
    /// Another one for the upper half of the body. Nil for a body that moves as a whole.
    package let torso: Pose?
    /// How large its bones are along their own axes, by their numbers.
    package let scales: [Int: SIMD3<Float>]
    /// The parts of the model that take turns and show now. Nil for a character without any.
    package let parts: Set<Int>?
    /// Whether a scene lets what is behind the whole model through. Nil as long as its faces tell it.
    package let isTransparent: Bool?
    /// How the transparent faces mix with what is behind them.
    package let blendMode: BlendMode
    /// How much of the light on the model is gone, from 0 to 1.
    package let fade: Float
}
