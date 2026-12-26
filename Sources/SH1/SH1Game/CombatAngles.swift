import Foundation
import SHCore
import SH1Assets
import simd

/// Native axes and 4096 angle units per turn. Both guns and melee
/// reconstruct the line from two angles, including the signed shifts.
struct CombatAngles {
    /// The table at 0x800AFBFC in BODYPROG.BIN, which holds the angles of (n + 3/8) / 1024 for n up to 1024.
    private static let tangents = (0...1024).map { n in
        Int((atan((Double(n) + 0.375) / 1024) * 2048 / .pi).rounded())
    }

    let yaw, pitch: Int

    init(yaw: Int, pitch: Int) {
        self.yaw = yaw
        self.pitch = pitch
    }

    init(_ v: SIMD3<Int>) {
        yaw = Self.angle(v.x, v.z)
        pitch = Self.angle(CombatRoot.whole(v.x * v.x + v.z * v.z), v.y)
    }

    /// `ratan2`, to the last bit. It looks the quotient up in steps of 1/1024, cut short.
    static func angle(_ x: Int, _ z: Int) -> Int {
        let side = abs(x), front = abs(z)
        guard side + front > 0 else { return 0 }

        let turn = side < front ? tangents[(side << 10) / front] : 1024 - tangents[(front << 10) / side]
        let half = z < 0 ? 2048 - turn : turn
        return x < 0 ? -half : half
    }

    /// `Math_Sin`. The table of the original holds the rounded values.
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
/// A number that would not fit the registers of the original loses its low bits.
enum CombatRoot {
    private static let table = (64...255).map { Int(sqrt(Double($0) * 262144)) }

    static func q12(_ n: Int) -> Int {
        guard n > 0 else { return 0 }
        guard n <= UInt32.max else { return q12(n >> 8) << 4 }

        let shift = (UInt32(n).leadingZeroBitCount & 30) - 24
        let entry = table[(n << shift) - 64]
        return entry >> ((shift + 6) >> 1)
    }

    /// SquareRoot0, the root of a whole number.
    static func whole(_ n: Int) -> Int {
        guard n > 0 else { return 0 }
        guard n <= UInt32.max else { return whole(n >> 8) << 4 }

        let even = UInt32(n).leadingZeroBitCount & 30
        return (table[(n << (even - 24)) - 64] << ((31 - even) >> 1)) >> 12
    }

    /// vwRet3DLength on level ground, with the shift of Math_MagnitudeShiftGet.
    static func length(_ way: SIMD2<Int>) -> Int {
        let largest = max(abs(way.x), abs(way.y))
        let shift = largest < 16384 ? 0 : largest < 262144 ? 4 : largest < 4194304 ? 8 : 12
        let x = way.x >> shift, z = way.y >> shift
        return whole(x * x + z * z) << shift
    }
}
