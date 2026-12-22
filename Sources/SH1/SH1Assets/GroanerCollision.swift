import Foundation
import SHCore

/// The PAL MAP2_S00 overlay has a different layout from the addresses
/// embedded in the decompilation's sharedData names. Each row is 10 Q12 shorts.
package struct GroanerCollision: Sendable {
    package struct Shape: Sendable {
        package let top, bottom, aim, radius: Float
        package let offset: SIMD2<Float>
    }

    private let data: Data

    init(_ overlay: Data) throws {
        // EUR references at +1db4c (jump), +1dae4 (windup), +1d9ac (run),
        // +1cde0 (idle) and +1cfc0 (front recoil), relative to 800cb370.
        let start = 0x25838
        try overlay.check(start, 287 * 20)
        for (reference, row) in [(0x1db4c, 0), (0x1dae4, 30), (0x1d9ac, 43), (0x1cde0, 51), (0x1cfc0, 65),
                                 (0x1d23c, 156), (0x1d760, 273)] {
            guard overlay.u16(reference) == 0x0ba8 + row * 20 else {
                throw FormatError("Unknown MAP2_S00 Groaner collision layout.")
            }
        }
        data = overlay.subdata(in: start..<(start + 287 * 20))
    }

    private func row(_ key: Int) -> Int {
        switch key {
        case 94...110:
            let i = key - 94
            return 273 + min(13, i - (i >= 13 ? 1 : 0) - (i >= 15 ? 1 : 0))
        case 134...164: return 156 + key - 134 - (key >= 162 ? 1 : 0)
        case 214...243: return key - 214
        case 346...362:
            let i = key - 346
            return 30 + i - [3,9,12,13].filter { i >= $0 }.count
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
        return Shape(top: -q(0), bottom: -q(4), aim: -q(6), radius: q(10), offset: [q(12),q(14)])
    }
}
