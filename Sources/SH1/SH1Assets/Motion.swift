import SHCore
import Foundation
import simd

/// In the axes and units of the disc: Y points down, 1/256 m.
package struct Transform: Sendable {
    package var basis: simd_float3x3
    package var offset: SIMD3<Float>

    package init(basis: simd_float3x3 = matrix_identity_float3x3, offset: SIMD3<Float> = .zero) {
        self.basis = basis
        self.offset = offset
    }

    package func point(_ v: SIMD3<Float>) -> SIMD3<Float> { basis * v + offset }
}

/// HERO keys use one numbering scheme across the base, weapon and map banks.
/// Weapon and map files contain packed continuations without their own ANM header.
package enum HeroAnimation {
    package static let firstWeaponKey = 568
    static let keySize = 156
    static let footReactions = 801..<831
    static let headReaction = 801..<816

    static func mapBytes(_ keys: Range<Int>) -> Range<Int> {
        let start = (keys.lowerBound - HeroKeys.first) * keySize
        return start..<(start + keys.count * keySize)
    }
}

/// A validated ANM skeleton. Resolve parent order once, before sampling any poses.
struct Motion: Sendable {
    struct Joint: Sendable {
        let parent, rotation, translation: Int
        let bind: SIMD3<Float>
    }

    let data: Data
    let frames, start, stride, translations: Int
    let scale: Float
    let joints: [Joint]
    let order: [Int]

    init(_ bytes: Data) throws {
        try bytes.check(0, 20)
        data = bytes
        start = bytes.u16(0)
        let rotations = bytes.u8(2)
        translations = bytes.u8(3)
        stride = bytes.u16(4)
        let count = bytes.u16(6)
        frames = bytes.u16(16)
        guard (1...64).contains(count), start >= 20 + count * 6, frames > 0,
            stride == rotations * 9 + translations * 3, stride > 0, bytes[18] <= 8,
            start + frames * stride <= bytes.u32(12)
        else { throw FormatError("Invalid ANM header.") }
        try bytes.check(start, frames * stride)
        scale = Float(1 << bytes.u8(18))
        var bones = [Joint]()
        for i in 0..<count {
            let p = 20 + i * 6
            let parent = bytes.i8(p), r = bytes.i8(p + 1), t = bytes.i8(p + 2)
            guard (-1..<count).contains(parent), (-1..<rotations).contains(r),
                (-1..<translations).contains(t)
            else { throw FormatError("Invalid ANM joint.") }
            bones.append(Joint(parent: parent, rotation: r, translation: t, bind: bytes.xyz(p + 3)))
        }
        // Some rigs declare their parents after the limbs.
        var sorted = [Int]()
        while sorted.count < count {
            let before = sorted.count
            for i in bones.indices where !sorted.contains(i) {
                if bones[i].parent == -1 || sorted.contains(bones[i].parent) { sorted.append(i) }
            }
            guard sorted.count > before else { throw FormatError("Cyclic ANM skeleton.") }
        }
        order = sorted
        joints = bones
    }

    private func local(_ joint: Joint, at p: Int, in bank: Data? = nil) -> Transform {
        let data = bank ?? self.data
        var basis = matrix_identity_float3x3
        if joint.rotation >= 0 {
            let r = p + translations * 3 + joint.rotation * 9
            basis = simd_float3x3(rows: [data.xyz(r), data.xyz(r + 3), data.xyz(r + 6)]) * (1.0 / 128)
        }
        let animated = joint.translation > 0 || (joint.translation == 0 && joint.rotation < 0)
        let t = animated ? data.xyz(p + joint.translation * 3) : joint.bind
        return Transform(basis: basis, offset: t * scale)
    }

    /// Where the joints rest in the space of their parents, in 1/256 m.
    var restingPlaces: [SIMD3<Int>] {
        joints.map { joint in
            let place = joint.bind * scale
            return [Int(place.x), Int(place.y), Int(place.z)]
        }
    }

    /// The joints of a key, each in the space of its parent.
    func joints(at frame: Int) -> [Transform] {
        joints.map { local($0, at: start + frame * stride) }
    }

    /// Composes joints that are in the space of their parents.
    func skeleton(of locals: [Transform]) -> [Transform] {
        var world = Array(repeating: Transform(), count: joints.count)
        for i in order {
            let parent = joints[i].parent < 0 ? Transform() : world[joints[i].parent]
            world[i] = Transform(
                basis: parent.basis * locals[i].basis,
                offset: parent.point(locals[i].offset))
        }
        return world
    }

    func pose(
        _ sample: PoseSample, from previous: PoseSample? = nil, blend: Float = 1,
        style: (any PoseStyle)? = nil, story: HeroKeys? = nil, headYaw: Float = 0, upper: WeaponLayer? = nil,
        mapBank: Data? = nil, groanerFlex: Float = 0, raisesLighter: Bool = false, torso: PoseSample? = nil
    ) -> [Transform] {
        func mix(_ a: Transform, _ b: Transform, _ t: Float) -> Transform {
            Transform(basis: a.basis + (b.basis - a.basis) * t, offset: a.offset + (b.offset - a.offset) * t)
        }
        func sampleJoint(_ joint: Joint, _ pose: PoseSample) -> Transform {
            let scene = story.flatMap { $0.contains(pose.frame) && $0.contains(pose.next) ? $0.bank : nil }
            if let bank = mapBank ?? scene, stride == HeroAnimation.keySize,
                min(pose.frame, pose.next) >= HeroKeys.first,
                max(pose.frame, pose.next) - HeroKeys.first < bank.count / stride
            {
                func key(_ frame: Int) -> Transform {
                    local(joint, at: (frame - HeroKeys.first) * stride, in: bank)
                }
                return mix(key(pose.frame), key(pose.next), pose.fraction)
            }
            func key(_ frame: Int) -> Transform {
                if let upper, stride == HeroAnimation.keySize, frame >= frames,
                    frame - frames < upper.bank.count / stride
                {
                    return local(joint, at: (frame - frames) * stride, in: upper.bank)
                }
                return local(joint, at: start + min(max(0, frame), frames - 1) * stride)
            }
            let first = key(pose.frame)
            if pose.fraction == 0 || pose.frame == pose.next { return first }
            return mix(first, key(pose.next), pose.fraction)
        }
        let styled = style?.joints(at: sample)
        let previousStyled = previous.flatMap { style?.joints(at: $0) }
        let locals = joints.enumerated().map { i, j in
            // Blend in joint-local space before composing the skeleton.
            let own = EnemyPose.Torso.joints.contains(i) ? torso ?? sample : sample
            var transform = styled?[i] ?? sampleJoint(j, own)
            if let previous, blend < 1 {
                transform = mix(previousStyled?[i] ?? sampleJoint(j, previous), transform, max(0, blend))
            }
            // ANM 0 is the animated root here. Its translation comes
            // from the lower track even when a link crosses banks.
            if let upper, stride == HeroAnimation.keySize, (1...10).contains(i) {
                var weapon = sampleJoint(j, upper.sample)
                // Player combat flex. The torso gets half of the vertical
                // correction and each upper arm gets the other half.
                let halfPitch = Float(CombatBone.angle(upper.pitch) >> 1) * .pi / 2048
                if i == 1 && (upper.pitch != 0 || upper.yaw != 0) {
                    let x = simd_quatf(angle: halfPitch, axis: [1, 0, 0])
                    let y = simd_quatf(angle: upper.yaw, axis: [0, 1, 0])
                    weapon.basis = weapon.basis * simd_float3x3(y * x)
                } else if (i == 4 || i == 8) && upper.pitch != 0 {
                    let z = simd_quatf(angle: halfPitch, axis: [0, 0, 1])
                    weapon.basis = simd_float3x3(z) * weapon.basis
                }
                transform = mix(transform, weapon, upper.weight)
            }
            if groanerFlex != 0 && (i == 1 || i == 3 || i == 4) {
                let yaw = i == 1 ? groanerFlex : groanerFlex / 4
                transform.basis = transform.basis * simd_float3x3(simd_quatf(angle: yaw, axis: [0, 1, 0]))
            }
            // Bone_ExtraRotationSet applies Harry's look offset after the local ANM rotation.
            if i == 2, headYaw != 0 {
                transform.basis = transform.basis * simd_float3x3(simd_quatf(angle: headYaw, axis: [0, 1, 0]))
            }
            if raisesLighter, let turn = LighterArm.turns[i] { transform.basis = transform.basis * turn }
            return transform
        }

        var pose = skeleton(of: locals)
        style?.adjust(&pose, at: sample, from: previous, blend: blend)
        return pose
    }
}

private extension Data {
    func xyz(_ p: Int) -> SIMD3<Float> {
        SIMD3(Float(i8(p)), Float(i8(p + 1)), Float(i8(p + 2)))
    }
}
