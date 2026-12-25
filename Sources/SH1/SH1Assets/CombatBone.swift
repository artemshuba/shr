import Foundation
import SHCore
import simd

/// The simulation reads the Q8 work matrix, before the optional visual idle
/// fit. Rotation rows are Q12. Coordinates use the disc's down/forward axes.
package struct CombatBone: Sendable {
    package typealias Vector = SIMD3<Int>
    package var x, y, z: Vector
    package var offset = Vector.zero

    /// The rotation alone, for bones that are floating point.
    var basis: simd_float3x3 {
        simd_float3x3(rows: [SIMD3<Float>(x), SIMD3<Float>(y), SIMD3<Float>(z)]) * (1.0 / 4096)
    }

    package init(x: Vector, y: Vector, z: Vector, offset: Vector = .zero) {
        self.x = x
        self.y = y
        self.z = z
        self.offset = offset
    }

    static func angle(_ radians: Float) -> Int { Int((radians * 2048 / .pi).rounded()) }

    static func sine(_ a: Int) -> Int {
        Int((4096 * sin(Double(a & 4095) * .pi / 2048)).rounded())
    }

    // libkmath.s Math_RotMatrixZxyNegGte. The two GPL terms shift
    // before averaging, and signed halves here truncate towards zero.
    package static func rotation(pitch: Int, yaw: Int, roll: Int = 0) -> Self {
        let sx = sine(-pitch), cx = sine(1024 - pitch)
        let sy = sine(yaw), cy = sine(1024 + yaw)
        let sum = -roll - yaw, difference = yaw - roll
        let cosSum = sine(1024 + sum), cosDifference = sine(1024 + difference)
        let sinDifference = sine(difference)
        let a = (sine(sum) * (4096 + sx)) >> 12
        let b = ((sinDifference * sx) >> 12) - sinDifference
        let c = ((-cosDifference * sx) >> 12) + cosDifference
        let d = ((cosSum * sx) >> 12) + cosSum
        return Self(
            x: [(c + d) / 2, (a - b) / 2, (cx * sy) >> 12],
            y: [(cx * sine(roll)) >> 12, (cx * sine(roll + 1024)) >> 12, sx],
            z: [(a + b) / 2, (c - d) / 2, (cx * cy) >> 12])
    }

    // RotMatrixZ_Apply shifts each product separately, unlike GTE MVMVA.
    mutating func raiseArm(_ pitch: Int) {
        let s = Self.sine(pitch), c = Self.sine(pitch + 1024)
        let first = ((x &* c) &>> 12) &- ((y &* s) &>> 12)
        y = ((x &* s) &>> 12) &+ ((y &* c) &>> 12)
        x = first
    }

    /// MulMatrix2 with a turn in the parent's space. The joint stays in place.
    func turned(yaw: Int) -> Self {
        var result = Self.rotation(pitch: 0, yaw: yaw).appending(self)
        result.offset = offset
        return result
    }

    /// MulMatrix with a turn in the joint's own space.
    func spun(pitch: Int, yaw: Int, roll: Int) -> Self {
        appending(Self.rotation(pitch: pitch, yaw: yaw, roll: roll))
    }

    /// All nine entries times a Q12 factor. Children inherit it.
    func scaled(by factor: Int) -> Self {
        Self(x: (x &* factor) &>> 12, y: (y &* factor) &>> 12, z: (z &* factor) &>> 12, offset: offset)
    }

    private func product(_ a: Vector, _ b: Vector) -> Int {
        (a.x * b.x + a.y * b.y + a.z * b.z) >> 12
    }

    package func point(_ v: Vector) -> Vector {
        offset &+ Vector(product(x, v), product(y, v), product(z, v))
    }

    func world(_ v: Vector = .zero) -> SIMD3<Float> {
        SIMD3<Float>(point(v)) * SIMD3<Float>(1, -1, -1) / 256
    }

    func appending(_ child: Self) -> Self {
        let a = Vector(child.x.x, child.y.x, child.z.x)
        let b = Vector(child.x.y, child.y.y, child.z.y)
        let c = Vector(child.x.z, child.y.z, child.z.z)
        func row(_ r: Vector) -> Vector { [product(r, a), product(r, b), product(r, c)] }
        return Self(x: row(x), y: row(y), z: row(z), offset: point(child.offset))
    }
}

extension Motion {
    // HB_BASE frame 568 continues in the equipped bank. Link rows can
    // straddle the two files, including the hips during a change of gait.
    func combatLocal(_ index: Int, _ sample: PoseSample, bank: Data, firstFrame: Int? = nil) -> CombatBone {
        func key(_ frame: Int) -> (data: Data, base: Int) {
            let base = firstFrame ?? frames
            if frame >= base, frame - base < bank.count / stride {
                return (bank, (frame - base) * stride)
            }
            return (data, start + max(0, min(frames - 1, frame)) * stride)
        }
        let first = key(sample.frame), next = key(sample.next)
        let alpha = Int((sample.fraction * 4096).rounded())
        let joint = joints[index]
        func value(_ i: Int, shift: Int) -> Int {
            let a = first.data.i8(first.base + i), b = next.data.i8(next.base + i)
            return (a << shift) + (((b - a) * alpha) >> (12 - shift))
        }
        func row(_ r: Int) -> SIMD3<Int> {
            let i = translations * 3 + joint.rotation * 9 + r * 3
            return [value(i, shift: 5), value(i + 1, shift: 5), value(i + 2, shift: 5)]
        }
        var result = CombatBone(x: row(0), y: row(1), z: row(2))
        if joint.translation >= 0 {
            let i = joint.translation * 3, shift = data.u8(18)
            result.offset = [value(i, shift: shift), value(i + 1, shift: shift), value(i + 2, shift: shift)]
            if joint.translation == 0 { result.offset.y -= data.u8(19) }
        } else {
            result.offset = SIMD3<Int>(joint.bind * scale)
        }
        return result
    }

    /// Anim_BonesUpdate copies the hips translation to the torso after
    /// either mask. Compose only the ancestors used by this contact.
    func combatBone(
        _ index: Int, bank: Data, lower: PoseSample, upper: PoseSample?,
        position: SIMD3<Float>, heading: Int, pitch: Int, yaw: Int, firstFrame: Int? = nil
    ) -> CombatBone {
        var root = CombatBone.rotation(pitch: 0, yaw: heading)
        let q = (position * SIMD3<Float>(1, -1, -1) * 4096).rounded(.toNearestOrAwayFromZero)
        root.offset = SIMD3<Int>(q) &>> 4
        var path: UInt64 = 0
        var next = index
        while next > 0 {
            path |= 1 << next
            next = joints[next].parent
        }
        for i in order where path & (1 << i) != 0 {
            let sample = i <= 10 ? upper ?? lower : lower
            var local = combatLocal(i, sample, bank: bank, firstFrame: firstFrame)
            if i == 1 {
                local.offset = combatLocal(11, lower, bank: bank, firstFrame: firstFrame).offset
                local = local.appending(.rotation(pitch: pitch >> 1, yaw: yaw))
            } else if i == 4 || i == 8 {
                local.raiseArm(pitch >> 1)
            }
            root = root.appending(local)
        }
        return root
    }
}
