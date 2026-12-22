import Foundation
import simd

struct Transform: Sendable {
    var basis = matrix_identity_float3x3
    var offset = SIMD3<Float>.zero

    func point(_ v: SIMD3<Float>) -> SIMD3<Float> { basis * v + offset }
}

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
        guard (1...64).contains(count), start >= 20 + count*6, frames > 0,
              stride == rotations*9 + translations*3, stride > 0, bytes[18] <= 8,
              start + frames*stride <= bytes.u32(12) else { throw FormatError("Invalid ANM header.") }
        try bytes.check(start, frames * stride)
        scale = Float(1 << bytes.u8(18))
        var bones = [Joint]()
        for i in 0..<count {
            let p = 20 + i*6
            let parent = bytes.i8(p), r = bytes.i8(p+1), t = bytes.i8(p+2)
            guard (-1..<count).contains(parent), (-1..<rotations).contains(r),
                  (-1..<translations).contains(t) else { throw FormatError("Invalid ANM joint.") }
            bones.append(Joint(parent: parent, rotation: r, translation: t, bind: bytes.xyz(p+3)))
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

    private func local(_ joint: Joint, at p: Int) -> Transform {
        var basis = matrix_identity_float3x3
        if joint.rotation >= 0 {
            let r = p + translations*3 + joint.rotation*9
            basis = simd_float3x3(rows: [data.xyz(r), data.xyz(r+3), data.xyz(r+6)]) * (1.0/128)
        }
        let animated = joint.translation > 0 || (joint.translation == 0 && joint.rotation < 0)
        let t = animated ? data.xyz(p + joint.translation*3) : joint.bind
        return Transform(basis: basis, offset: t * scale)
    }

    func pose(_ sample: PoseSample, from previous: PoseSample? = nil, blend: Float = 1) -> [Transform] {
        func mix(_ a: Transform, _ b: Transform, _ t: Float) -> Transform {
            Transform(basis: a.basis + (b.basis - a.basis) * t, offset: a.offset + (b.offset - a.offset) * t)
        }
        func sampleJoint(_ joint: Joint, _ pose: PoseSample) -> Transform {
            let p = start + min(max(0, pose.frame), frames-1)*stride
            let q = start + min(max(0, pose.next), frames-1)*stride
            let first = local(joint, at: p)
            if pose.fraction == 0 || p == q { return first }
            return mix(first, local(joint, at: q), pose.fraction)
        }
        var world = Array(repeating: Transform(), count: joints.count)
        for i in order {
            let j = joints[i]
            let parent = j.parent < 0 ? Transform() : world[j.parent]
            // Blend in joint-local space before composing the skeleton.
            var transform = sampleJoint(j, sample)
            if let previous, blend < 1 {
                transform = mix(sampleJoint(j, previous), transform, max(0, blend))
            }
            world[i] = Transform(basis: parent.basis * transform.basis,
                                 offset: parent.point(transform.offset))
        }
        return world
    }
}

private extension Data {
    func xyz(_ p: Int) -> SIMD3<Float> {
        SIMD3(Float(i8(p)), Float(i8(p+1)), Float(i8(p+2)))
    }
}
