import Foundation
import simd

/// One MAP0 camera road, converted at the disc boundary to scene metres
/// (+Y up, -Z forward). The switch region follows Harry, the rail limits the eye.
package struct CameraZone: Sendable {
    package struct Region: Sendable {
        package let low, high: SIMD2<Float>

        fileprivate init(_ data: Data, at p: Int) throws {
            low = SIMD2(Float(data.i16(p)), -Float(data.i16(p + 6))) / 16
            high = SIMD2(Float(data.i16(p + 2)), -Float(data.i16(p + 4))) / 16
            guard low.x <= high.x, low.y <= high.y else {
                throw FormatError("Inverted camera region at \(p).")
            }
        }
    }

    package enum Size: Int, Sendable { case tiny, small, wide, outdoor }
    package enum Priority: Int, Sendable { case road, effect, event }
    package enum Elevation: Int, Sendable { case chase, settle, distance, bounded }
    package enum View: Sendable {
        case chase
        case settle(from: Float, to: Float)
        case fixed(yaw: Float, pitch: Float)
    }

    package let id: Int
    package let trigger, rail: Region
    package let size: Size
    package let priority: Priority
    package let elevation: Elevation
    package let heights: ClosedRange<Float>
    package let watchHeight: Float
    package let view: View
    package let cutOnEntry, cutOnExit, excludeFront, limitSky, merge: Bool
    package let requiresEnemy, excludesEnemy: Bool

    private struct Flags: OptionSet {
        let rawValue: UInt8
        static let end = Self(rawValue: 1 << 0)
        static let cutOnEntry = Self(rawValue: 1 << 1)
        static let cutOnExit = Self(rawValue: 1 << 2)
        static let allowFront = Self(rawValue: 1 << 3)
        static let limitSky = Self(rawValue: 1 << 4)
        static let excludeEnemy = Self(rawValue: 1 << 5)
        static let requireEnemy = Self(rawValue: 1 << 6)
        static let merge = Self(rawValue: 1 << 7)
    }

    /// SLES-01514 stores 24-byte VC_ROAD_DATA records in the map header.
    /// The terminator precedes unrelated overlay data, never read past it.
    static func decode(_ data: Data) throws -> [Self] {
        let tableStart = 0x3d0
        let recordSize = 24
        let recordLimit = 128
        var zones = [Self]()
        for index in 0..<recordLimit {
            let p = tableStart + recordSize * index
            try data.check(p, recordSize)
            let flags = Flags(rawValue: data[p + 16])
            if flags.contains(.end) {
                guard !zones.isEmpty else { throw FormatError("Empty camera table.") }
                return zones
            }
            let packed = data.u8(p + 17)
            guard let size = Size(rawValue: packed & 3),
                let priority = Priority(rawValue: (packed >> 2) & 7),
                let elevation = Elevation(rawValue: packed >> 5)
            else {
                throw FormatError("Unknown camera region type at \(index).")
            }
            let a = Float(data.i8(p + 22)) * .pi / 128
            let b = Float(data.i8(p + 23)) * .pi / 128
            let view: View
            switch data.u8(p + 21) >> 4 {
            case 0: view = .chase
            case 1: view = .settle(from: a, to: b)
            case 2: view = .fixed(yaw: b, pitch: -a)
            default: throw FormatError("Unsupported camera movement at \(index).")
            }
            // One enemy-only café record has its height endpoints reversed.
            let h0 = -Float(data.i8(p + 18)) / 16, h1 = -Float(data.i8(p + 19)) / 16
            zones.append(
                try Self(
                    id: index, trigger: Region(data, at: p), rail: Region(data, at: p + 8),
                    size: size, priority: priority, elevation: elevation,
                    heights: min(h0, h1)...max(h0, h1), watchHeight: -Float(data.i8(p + 20)) / 16,
                    view: view, cutOnEntry: flags.contains(.cutOnEntry), cutOnExit: flags.contains(.cutOnExit),
                    excludeFront: !flags.contains(.allowFront), limitSky: flags.contains(.limitSky),
                    merge: flags.contains(.merge), requiresEnemy: flags.contains(.requireEnemy),
                    excludesEnemy: flags.contains(.excludeEnemy)))
        }
        throw FormatError("Unterminated camera table.")
    }
}
