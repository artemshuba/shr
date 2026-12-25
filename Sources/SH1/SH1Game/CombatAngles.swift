import Foundation
import SHCore
import SH1Assets
import simd

/// Native axes and 4096 angle units per turn. Both guns and melee
/// reconstruct the line from two angles, including the signed shifts.
struct CombatAngles {
    let yaw, pitch: Int

    init(yaw: Int, pitch: Int) {
        self.yaw = yaw
        self.pitch = pitch
    }

    init(_ v: SIMD3<Int>) {
        yaw = Self.angle(v.x, v.z)
        pitch = Self.angle(Int(sqrt(Double(v.x * v.x + v.z * v.z))), v.y)
    }

    static func angle(_ x: Int, _ z: Int) -> Int {
        Int((atan2(Double(x), Double(z)) * 2048 / .pi).rounded())
    }

    // Approximate libkmath's sine table with rounded host sine.
    static func sine(_ angle: Int) -> Int {
        Int((4096 * sin(Double(angle & 4095) * .pi / 2048)).rounded())
    }

    var direction: SIMD3<Int> {
        let scale = Self.sine(pitch)
        return [
            (scale * Self.sine(yaw)) >> 12, Self.sine(pitch + 1024),
            (scale * Self.sine(yaw + 1024)) >> 12,
        ]
    }
}

/// Math_SquareRootQ12 and SquareRoot12 truncate the input to an even
/// exponent and a 64...255 mantissa. Tiny range changes can share a bucket.
enum CombatRoot {
    private static let table = (64...255).map { Int(sqrt(Double($0) * 262144)) }

    static func q12(_ n: Int) -> Int {
        guard n > 0 else { return 0 }
        let shift = (UInt32(n).leadingZeroBitCount & 30) - 24
        let entry = table[(n << shift) - 64]
        return entry >> ((shift + 6) >> 1)
    }

    /// SquareRoot0, the root of a whole number.
    static func whole(_ n: Int) -> Int {
        guard n > 0 else { return 0 }
        let even = UInt32(n).leadingZeroBitCount & 30
        return (table[(n << (even - 24)) - 64] << ((31 - even) >> 1)) >> 12
    }
}
