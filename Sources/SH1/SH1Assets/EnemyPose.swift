import SHCore

/// Unmodified skeletal animation. The root and each parent composition
/// are quantized before child transforms, just like the contact sockets.
package struct EnemyPose: Sendable {
    private let bones: [CombatBone]

    package init(model: CharacterModel, sample: PoseSample, position: SIMD3<Int>, yaw: Int, roll: Int = 0) {
        let rig = model.motion
        var root = CombatBone.rotation(pitch: 0, yaw: yaw, roll: roll)
        root.offset = position &>> 4
        var pose = Array(repeating: root, count: rig.joints.count)
        for index in rig.order where index > 0 {
            let parent = pose[rig.joints[index].parent]
            pose[index] = parent.appending(rig.combatLocal(index, sample, bank: rig.data))
        }
        bones = pose
    }

    /// The same joints for the renderer, in world space.
    package var characterPose: CharacterPose { CharacterPose(bones) }

    package func positions(model: CharacterModel) -> [SIMD3<Float>] {
        model.combatPositions(bones)
    }

    package func joint(_ index: Int) -> SIMD3<Int> { bones[index].offset &<< 4 }
}
