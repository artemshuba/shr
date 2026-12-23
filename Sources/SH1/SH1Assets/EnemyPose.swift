import SHCore

/// Unmodified skeletal animation. The root and each parent composition
/// are quantized before child transforms, just like the contact sockets.
package struct EnemyPose: Sendable {
    /// A turn that the enemy's code adds to one joint after the animation.
    package struct Turn: Sendable {
        let joint: Int
        let yaw: Int

        package init(joint: Int, yaw: Int) {
            self.joint = joint
            self.yaw = yaw
        }
    }

    let bones: [CombatBone]

    package init(
        model: CharacterModel, sample: PoseSample, position: SIMD3<Int>, yaw: Int, roll: Int = 0,
        turn: Turn? = nil
    ) {
        let rig = model.motion
        var root = CombatBone.rotation(pitch: 0, yaw: yaw, roll: roll)
        root.offset = position &>> 4
        var pose = Array(repeating: root, count: rig.joints.count)
        for index in rig.order where index > 0 {
            let parent = pose[rig.joints[index].parent]
            var local = rig.combatLocal(index, sample, bank: rig.data)
            if let turn, turn.joint == index { local = local.turned(yaw: turn.yaw) }
            pose[index] = parent.appending(local)
        }
        bones = pose
    }

    /// The same joints for the renderer, in world space.
    package var characterPose: CharacterPose { CharacterPose(bones) }

    package func positions(model: CharacterModel) -> [SIMD3<Float>] {
        model.combatPositions(bones)
    }

    package func joint(_ index: Int) -> SIMD3<Int> { bones[index].offset &<< 4 }

    /// A Q8 point that moves with a joint, in Q12.
    package func joint(_ index: Int, point: SIMD3<Int>) -> SIMD3<Int> { bones[index].point(point) &<< 4 }
}
