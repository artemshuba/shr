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
            /// The turn comes after it and lifts an arm. RotMatrixZ
            case raise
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

        /// An arm that is lifted from where its animation has it.
        package init(raising joint: Int, by angle: Int) {
            self.joint = joint
            pitch = angle
            yaw = 0
            roll = 0
            axes = .raise
        }

        func apply(to bone: CombatBone) -> CombatBone {
            switch axes {
            case .parent: return bone.turned(yaw: yaw)
            case .joint: return bone.spun(pitch: pitch, yaw: yaw, roll: roll)
            case .raise:
                var bone = bone
                bone.raiseArm(pitch)
                return bone
            }
        }
    }

    /// Another animation for the upper half of a body with the joints of a person.
    package struct Torso: Sendable {
        /// The joint that the others of the upper half hang on, and all of them. HARRY_UPPER_BODY_BONE_MASK
        fileprivate static let root = 1, joints = 1...10

        let sample: PoseSample
        /// Where the root is, native Q8, or nil where its animation has it.
        let place: SIMD3<Int>?

        package init(sample: PoseSample, place: SIMD3<Int>? = nil) {
            self.sample = sample
            self.place = place
        }
    }

    let bones: [CombatBone]

    /// `scale` is Q12 and makes the whole body larger.
    package init(
        model: CharacterModel, sample: PoseSample, position: SIMD3<Int>, yaw: Int, roll: Int = 0,
        scale: Int = 4096, torso: Torso? = nil, turns: [Turn] = []
    ) {
        let rig = model.motion
        var root = CombatBone.rotation(pitch: 0, yaw: yaw, roll: roll).scaled(by: scale)
        root.offset = position &>> 4
        var pose = Array(repeating: root, count: rig.joints.count)
        for index in rig.order where index > 0 {
            let parent = pose[rig.joints[index].parent]
            let torso = Torso.joints.contains(index) ? torso : nil
            var local = rig.combatLocal(index, torso?.sample ?? sample, bank: rig.data)
            if index == Torso.root, let place = torso?.place { local.offset = place }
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
