import SHCore

/// The outdoor BIRD skeleton in world space. Collision, strikes and the
/// displayed mesh must read the same post-bend coordinates on the same tick.
package struct AirPose: Sendable {
    package typealias Vector = SIMD3<Int>
    private let bones: [CombatBone]

    package enum Scale: Int, Sendable {
        case normal = 4096, large = 4608, small = 3584
    }

    package init(
        model: CharacterModel, sample: PoseSample, position: Vector,
        yaw: Int, pitch: Int = 0, roll: Int = 0, bend: Int = 0,
        scale: Scale = .normal, shiftRoot: Bool = true
    ) {
        let rig = model.motion
        var root = CombatBone.rotation(pitch: pitch, yaw: yaw, roll: roll)
        if scale != .normal {
            root.x = (root.x &* scale.rawValue) &>> 12
            root.y = (root.y &* scale.rawValue) &>> 12
            root.z = (root.z &* scale.rawValue) &>> 12
        }
        let dx = shiftRoot ? (CombatBone.sine(yaw) * -696) >> 12 : 0
        let dz = shiftRoot ? (CombatBone.sine(yaw + 1024) * -696) >> 12 : 0
        root.offset = (position &+ [dx, 0, dz]) &>> 4
        var pose = Array(repeating: root, count: rig.joints.count)
        // BIRD has a second translated branch at joint 16, after its children.
        for joint in rig.order where joint > 0 {
            var local = rig.combatLocal(joint, sample, bank: rig.data)
            if bend != 0 {
                switch joint {
                case 10:
                    local = local.appending(.rotation(pitch: 0, yaw: (bend * 1228) >> 12))
                case 9:
                    local = local.appending(Self.diagonal(bend >> 1))
                case 1, 2:
                    local = local.appending(Self.diagonal((bend * 819) >> 12, reverse: joint == 2))
                default: break
                }
            }
            pose[joint] = pose[rig.joints[joint].parent].appending(local)
        }
        bones = pose
    }

    private static func diagonal(_ angle: Int, reverse: Bool = false) -> CombatBone {
        let c = CombatBone.sine(1024 + angle)
        let s = ((CombatBone.sine(angle) * 2896) >> 12) * (reverse ? -1 : 1)
        let a = (4096 + c) >> 1, b = (4096 - c) >> 1
        return CombatBone(x: [c, -s, s], y: [s, a, b], z: [-s, b, a])
    }

    package subscript(_ point: AirScreamerPoint) -> Vector {
        bones[point.joint].point(point.offset) &<< 4
    }

    /// The same joints for the renderer, in world space.
    package var characterPose: CharacterPose { CharacterPose(bones) }

    package func positions(model: CharacterModel) -> [SIMD3<Float>] {
        model.combatPositions(bones)
    }
}
