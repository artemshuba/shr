import Foundation
import SHCore

/// The PAL MAP2_S00 overlay has a different layout from the addresses
/// embedded in the decompilation's sharedData names. Each row is 10 Q12 shorts.
package struct GroanerCollision: Sendable {
    package struct Shape: Sendable {
        package let top, bottom, aim, radius: Float
        package let floor, outerRadius: Float
        package let offset, cylinder: SIMD2<Float>
    }

    private let data: Data

    init(_ overlay: Data) throws {
        // EUR references at +1db4c (jump), +1dae4 (windup), +1d9ac (run),
        // +1cde0 (idle), +1cf64 (walk) and +1cfc0 (front recoil), relative to 800cb370.
        let start = 0x25838
        try overlay.check(start, 301 * 20)
        for (reference, row) in [(0x1db4c, 0), (0x1dae4, 30), (0x1d9ac, 43), (0x1cde0, 51), (0x1cf64, 54), (0x1cfc0, 65),
                                 (0x1d0a8, 83), (0x1d18c, 101), (0x1d22c, 120), (0x1d23c, 156), (0x1d2e8, 186),
                                 (0x1d38c, 217), (0x1d4b8, 229), (0x1d5b4, 238),
                                 (0x1d654, 257), (0x1d760, 273), (0x1d90c, 287)] {
            guard overlay.u16(reference) == 0x0ba8 + row * 20 else {
                throw FormatError("Unknown MAP2_S00 Groaner collision layout.")
            }
        }
        data = overlay.subdata(in: start..<(start + 301 * 20))
    }

    private func row(_ key: Int) -> Int {
        switch key {
        case 0...16: return 257 + min(key, 15)
        case 39...77: return 120 + min(35, key - 39 - (key >= 54 ? 1 : 0) - (key >= 75 ? 1 : 0))
        case 78...93:
            let i = key - 78
            return 217 + (i < 9 ? max(0, min(5, i - 1)) : i - 4)
        case 114...130: return 83 + key - 112 - (key >= 122 ? 1 : 0)
        case 165...190:
            let i = key - 165
            if i < 6 { return 229 + min(1, i / 2) }
            if i < 10 { return 229 + min(4, i - 4) }
            return 229 + (i < 18 ? 5 : min(8, i / 2 - 3))
        case 244...265:
            let i = key - 244
            if i < 12 { return 287 + max(0, i - 1) - (i >= 9 ? 1 : 0) }
            return 287 + i / 2 + (i >= 16 ? 3 : 4)
        case 268...284: return 101 + key - 265 - (key >= 274 ? 1 : 0)
        case 288...318: return 186 + min(30, key - 286 - (key >= 316 ? 1 : 0))
        case 319...345:
            let i = key - 319
            if i < 7 { return 238 + i / 2 }
            if i < 16 { return 238 + min(8, i - 3 - (i > 9 ? 1 : 0)) }
            return 238 + i - 7 - (i >= 20 ? 1 : 0)
        case 94...111:
            let i = key - 94
            return 273 + min(13, i - (i >= 13 ? 1 : 0) - (i >= 15 ? 1 : 0))
        case 134...164: return 156 + key - 134 - (key >= 162 ? 1 : 0)
        case 214...243: return key - 214
        case 346...362:
            let i = key - 346
            return 30 + i - [3,9,12,13].filter { i >= $0 }.count
        case 371...396:
            let i = key - 371
            if i < 9 { return 54 + min(i, 3) }
            if i < 12 { return 58 }
            if i < 22 { return 54 + min(i / 2 - 1, 7) }
            return 54 + i - 14 - (i >= 24 ? 1 : 0)
        case 363...370: return 43 + key - 363
        case 191...206: return 51 + (key >= 196 ? 1 : 0) + (key >= 203 ? 1 : 0)
        case 19...36:
            let i = key - 16
            return 65 + i - 1 - (i >= 10 ? 1 : 0) - (i >= 20 ? 1 : 0)
        default: return 51
        }
    }

    package func shape(_ pose: PoseSample) -> Shape {
        let a = row(pose.frame) * 20, b = row(pose.next) * 20
        let t = Int(pose.fraction * 4096)
        func q(_ field: Int) -> Float {
            Float((data.i16(a + field) * (4096 - t) + data.i16(b + field) * t) >> 12) / 4096
        }
        return Shape(top: -q(0), bottom: -q(4), aim: -q(6), radius: q(10),
                     floor: -q(2), outerRadius: q(8), offset: [q(12),q(14)],
                     cylinder: [q(16),q(18)])
    }
}
