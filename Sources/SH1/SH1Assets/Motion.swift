import SHCore
import Foundation
import simd

struct Transform: Sendable {
    var basis = matrix_identity_float3x3
    var offset = SIMD3<Float>.zero

    func point(_ v: SIMD3<Float>) -> SIMD3<Float> { basis * v + offset }

    fileprivate mutating func add(_ value: Transform, weight: Float) {
        basis += value.basis * weight
        offset += value.offset * weight
    }
}

/// HERO keys use one numbering scheme across the base, weapon and map banks.
/// Weapon and map files contain packed continuations without their own ANM header.
package enum HeroAnimation {
    package static let firstWeaponKey = 568
    static let keySize = 156
    static let footReactions = 801..<831
    static let headReaction = 801..<816

    static func mapBytes(_ keys: Range<Int>) -> Range<Int> {
        let start = (keys.lowerBound - OpeningTrack.firstMapFrame) * keySize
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

    /// A periodic low-pass fit for small movements around a resting pose.
    /// Work on joint-local deltas so constant bind offsets stay exact. Sampling
    /// the fit directly keeps velocity continuous at keys and the loop seam.
    struct RestLoop: Sendable {
        private let frames: ClosedRange<Int>
        private let mean: [Transform]
        private let harmonics: [(cosine: [Transform], sine: [Transform])]

        init(motion: Motion, frames: ClosedRange<Int>, harmonics count: Int) {
            self.frames = frames
            let n = Float(frames.count)
            let first = motion.joints.map { motion.local($0, at: motion.start + frames.lowerBound * motion.stride) }
            let deltas = frames.map { frame in
                first.indices.map { j in
                    let value = motion.local(motion.joints[j], at: motion.start + frame * motion.stride)
                    return Transform(basis: value.basis - first[j].basis, offset: value.offset - first[j].offset)
                }
            }
            func sum(_ initial: [Transform], weight: (Float) -> Float) -> [Transform] {
                var result = initial
                for (i, key) in deltas.enumerated() {
                    let w = weight(2 * .pi * Float(i) / n)
                    for j in key.indices { result[j].add(key[j], weight: w) }
                }
                return result
            }
            mean = sum(first) { _ in 1 / n }
            let blank = Array(repeating: Transform(basis: matrix_identity_float3x3 * 0), count: first.count)
            harmonics = (1...count).map { k in
                (
                    sum(blank) { 2 / n * cos(Float(k) * $0) },
                    sum(blank) { 2 / n * sin(Float(k) * $0) }
                )
            }
        }

        func locals(_ sample: PoseSample) -> [Transform]? {
            guard frames.contains(sample.frame), frames.contains(sample.next) else { return nil }
            let from = sample.frame - frames.lowerBound
            let to =
                sample.frame == frames.upperBound && sample.next == frames.lowerBound
                ? frames.count : sample.next - frames.lowerBound
            let phase = Float(from) + Float(to - from) * sample.fraction
            let angle = 2 * Float.pi * phase / Float(frames.count)
            var pose = mean
            for (i, pair) in harmonics.enumerated() {
                let t = Float(i + 1) * angle
                let c = cos(t), s = sin(t)
                for j in pose.indices {
                    pose[j].add(pair.cosine[j], weight: c)
                    pose[j].add(pair.sine[j], weight: s)
                }
            }
            return pose
        }
    }

    func pose(
        _ sample: PoseSample, from previous: PoseSample? = nil, blend: Float = 1,
        rest: RestLoop? = nil, opening: OpeningTrack? = nil, headYaw: Float = 0, upper: WeaponLayer? = nil,
        mapBank: Data? = nil, groanerFlex: Float = 0, raisesLighter: Bool = false
    ) -> [Transform] {
        func mix(_ a: Transform, _ b: Transform, _ t: Float) -> Transform {
            Transform(basis: a.basis + (b.basis - a.basis) * t, offset: a.offset + (b.offset - a.offset) * t)
        }
        func sampleJoint(_ joint: Joint, _ pose: PoseSample) -> Transform {
            let isScripted = OpeningTrack.isScripted(pose.frame) && OpeningTrack.isScripted(pose.next)
            if let bank = mapBank ?? (isScripted ? opening?.animation : nil), stride == HeroAnimation.keySize,
                min(pose.frame, pose.next) >= OpeningTrack.firstMapFrame,
                max(pose.frame, pose.next) - OpeningTrack.firstMapFrame < bank.count / stride
            {
                func key(_ frame: Int) -> Transform {
                    local(joint, at: (frame - OpeningTrack.firstMapFrame) * stride, in: bank)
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
        let currentRest = rest?.locals(sample)
        let previousRest = previous.flatMap { rest?.locals($0) }
        var world = Array(repeating: Transform(), count: joints.count)
        for i in order {
            let j = joints[i]
            let parent = j.parent < 0 ? Transform() : world[j.parent]
            // Blend in joint-local space before composing the skeleton.
            var transform = currentRest?[i] ?? sampleJoint(j, sample)
            if let previous, blend < 1 {
                transform = mix(previousRest?[i] ?? sampleJoint(j, previous), transform, max(0, blend))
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
            world[i] = Transform(
                basis: parent.basis * transform.basis,
                offset: parent.point(transform.offset))
        }
        return world
    }
}

private extension Data {
    func xyz(_ p: Int) -> SIMD3<Float> {
        SIMD3(Float(i8(p)), Float(i8(p + 1)), Float(i8(p + 2)))
    }
}
