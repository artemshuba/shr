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
        try GroanerMotion.validate(overlay)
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

    private static func row(_ key: Int) -> Int {
        switch key {
        case 0...16: return 257 + min(key, 15)
        case 39...77: return 120 + key - 39 - (key >= 54 ? 1 : 0) - (key >= 75 ? 1 : 0)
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
        case 288...318: return 186 + key - 286 - (key >= 316 ? 1 : 0)
        case 319...345:
            let i = key - 319
            if i < 7 { return 238 + i / 2 }
            if i < 16 { return 238 + min(8, i - 3 - (i > 9 ? 1 : 0)) }
            return 238 + i - 7 - (i >= 20 ? 1 : 0)
        case 94...111:
            let i = key - 94
            return 273 + i - (i >= 13 ? 1 : 0) - (i >= 15 ? 1 : 0)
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
            return 65 + i - 1 - (i >= 10 ? 1 : 0)
        default: return 51
        }
    }

    /// The second collision row is selected independently of the
    /// second skeleton key. Links use anim.alpha, active rows use time.
    package struct Rows: Sendable, Equatable {
        package let first, second, alpha: Int

        private init(_ first: Int, _ second: Int, _ alpha: Int) {
            self.first = first
            self.second = second
            self.alpha = alpha
        }

        package static func active(_ key: Int, fraction: Int) -> Rows {
            let first = row(key)
            let second: Int = switch key {
            case 15, 130, 164, 243, 284, 362: first + 1
            case 35, 36, 76, 77, 109, 110, 264, 317, 318: first
            case 93: 217
            case 190: 229
            case 206: 51
            case 328...331: key - 86
            case 345: 238
            case 370: 43
            case 396: 54
            default: row(key + 1)
            }
            return Rows(first, second, fraction)
        }

        // Groaner_CollisionUpdate does not write an idle link for any
        // other saved key. In that case the caller retains the old shape.
        package static func link(_ motion: GroanerMotion, relative: Int, alpha: Int) -> Rows? {
            let pair: (Int, Int)
            switch motion {
            case .idle:
                switch relative {
                case 5: pair = (82, 51)
                case 13: pair = (100, 51)
                case 25: pair = (119, 51)
                default: return nil
                }
            case .walk:
                let start = relative == 100 ? 54 : 51 + (relative >= 5 ? 1 : 0) + (relative >= 12 ? 1 : 0)
                pair = (start, 54)
            case .run: pair = (43, 43)
            case .windup: pair = (30, 30)
            case .jump: pair = (42, 0)
            case .recoilFront: pair = (67, 67)
            case .recoilRight: pair = (85, 85)
            case .recoilLeft: pair = (104, 104)
            case .fallFront: pair = (120, 120)
            case .fallRight: pair = (156, 156)
            case .fallLeft: pair = (186, 186)
            case .stunnedFront: pair = (217, 217)
            case .stunnedRight: pair = (229, 229)
            case .stunnedLeft: pair = (238, 238)
            case .flinchFront, .dieFront: pair = (row(78 + relative), 257)
            case .flinchRight, .dieRight: pair = (row(165 + relative), 273)
            case .flinchLeft, .dieLeft: pair = (row(319 + relative), 287)
            case .downFront: pair = (272, 272)
            case .downRight: pair = (286, 286)
            case .downLeft: pair = (300, 300)
            }
            return Rows(pair.0, pair.1, alpha)
        }

        package static func sample(_ motion: GroanerMotion, key: Int, fraction: Int) -> Rows {
            switch motion {
            case .downFront: Rows(272, 272, fraction)
            case .downRight: Rows(286, 286, fraction)
            case .downLeft: Rows(300, 300, fraction)
            default: active(key, fraction: fraction)
            }
        }
    }

    package func shape(_ pose: PoseSample) -> Shape {
        shape(.active(pose.frame, fraction: Int(pose.fraction * 4096)))
    }

    package func shape(_ rows: Rows) -> Shape {
        let a = rows.first * 20, b = rows.second * 20
        let t = rows.alpha
        func q(_ field: Int) -> Float {
            Float((data.i16(a + field) * (4096 - t) + data.i16(b + field) * t) >> 12) / 4096
        }
        return Shape(top: -q(0), bottom: -q(4), aim: -q(6), radius: q(10),
                     floor: -q(2), outerRadius: q(8), offset: [q(12),q(14)],
                     cylinder: [q(16),q(18)])
    }
}
