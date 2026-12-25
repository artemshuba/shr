import SHCore

/// Unmodified skeletal animation. The root and each parent composition
/// are quantized before child transforms, just like the contact sockets.
package struct EnemyPose: Sendable {
    /// A turn that the enemy's code adds to one joint after the animation.
    package struct Turn: Sendable {
        package enum Axes: Sendable {
            /// The turn comes after the joint's animation. MulMatrix2
            case parent
            /// The turn comes before it. MulMatrix
            case joint
        }

        let joint: Int
        let pitch, yaw, roll: Int
        let axes: Axes

        package init(joint: Int, yaw: Int, axes: Axes = .parent) {
            self.joint = joint
            pitch = 0
            self.yaw = yaw
            roll = 0
            self.axes = axes
        }

        /// A turn about the joint's own axes.
        package init(joint: Int, pitch: Int = 0, yaw: Int = 0, roll: Int = 0) {
            self.joint = joint
            self.pitch = pitch
            self.yaw = yaw
            self.roll = roll
            axes = .joint
        }

        func apply(to bone: CombatBone) -> CombatBone {
            switch axes {
            case .parent: bone.turned(yaw: yaw)
            case .joint: bone.spun(pitch: pitch, yaw: yaw, roll: roll)
            }
        }
    }

    let bones: [CombatBone]

    /// `scale` is Q12 and makes the whole body larger.
    package init(
        model: CharacterModel, sample: PoseSample, position: SIMD3<Int>, yaw: Int, roll: Int = 0,
        scale: Int = 4096, turns: [Turn] = []
    ) {
        let rig = model.motion
        var root = CombatBone.rotation(pitch: 0, yaw: yaw, roll: roll).scaled(by: scale)
        root.offset = position &>> 4
        var pose = Array(repeating: root, count: rig.joints.count)
        for index in rig.order where index > 0 {
            let parent = pose[rig.joints[index].parent]
            var local = rig.combatLocal(index, sample, bank: rig.data)
            for turn in turns where turn.joint == index { local = turn.apply(to: local) }
            pose[index] = parent.appending(local)
        }
        bones = pose
    }

    /// The same joints for the renderer, in world space.
    package var characterPose: CharacterPose { CharacterPose(bones) }

    /// ``characterPose`` with the meshes of the model that take turns, by their ILM numbers.
    package func characterPose(showing variants: Set<Int>) -> CharacterPose {
        CharacterPose(bones, variants: variants)
    }

    package func joint(_ index: Int) -> SIMD3<Int> { bones[index].offset &<< 4 }

    /// A Q8 point that moves with a joint, in Q12.
    package func joint(_ index: Int, point: SIMD3<Int>) -> SIMD3<Int> { bones[index].point(point) &<< 4 }
}
