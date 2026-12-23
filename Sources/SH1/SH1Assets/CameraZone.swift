import Foundation
import simd

/// One MAP0 camera road, converted at the disc boundary to scene metres
/// (+Y up, -Z forward). The switch region follows Harry, the rail limits the eye.
package struct CameraZone: Sendable {
    package struct Region: Sendable {
        package let low, high: SIMD2<Float>

        fileprivate init(_ data: Data, at p: Int) throws {
            // Signed Q4 bounds are stored X min/max, then Z min/max.
            // Reversing Z also swaps its lower and upper endpoints.
            let minX = data.i16(p), maxX = data.i16(p + 2)
            let minZ = data.i16(p + 4), maxZ = data.i16(p + 6)
            low = SIMD2(Float(minX), -Float(maxZ)) / 16
            high = SIMD2(Float(maxX), -Float(minZ)) / 16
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

    private enum Road {
        static let table = 0x3d0
        static let stride = 24
        static let limit = 128
        static let trigger = 0, rail = 8, flags = 16, attributes = 17
        static let firstHeight = 18, lastHeight = 19, watchHeight = 20
        static let movement = 21, firstAngle = 22, lastAngle = 23

        static func view(_ data: Data, at start: Int, index: Int) throws -> View {
            // Angles are signed bytes in 1/256 turn. Fixed cameras use the
            // first angle for pitch, which changes sign in scene coordinates.
            let first = Float(data.i8(start + firstAngle)) * .pi / 128
            let last = Float(data.i8(start + lastAngle)) * .pi / 128
            switch data.u8(start + movement) >> 4 {
            case 0: return .chase
            case 1: return .settle(from: first, to: last)
            case 2: return .fixed(yaw: last, pitch: -first)
            default: throw FormatError("Unsupported camera movement at \(index).")
            }
        }
    }

    /// SLES-01514 stores 24-byte VC_ROAD_DATA records in the map header.
    /// The terminator precedes unrelated overlay data, never read past it.
    static func decode(_ data: Data) throws -> [Self] {
        let data = Data(data)
        var zones = [Self]()
        for index in 0..<Road.limit {
            let p = Road.table + Road.stride * index
            try data.check(p, Road.stride)
            let flags = Flags(rawValue: data[p + Road.flags])
            if flags.contains(.end) {
                guard !zones.isEmpty else { throw FormatError("Empty camera table.") }
                return zones
            }
            // Low to high bits encode size (2), priority (3) and elevation (3).
            let packed = data.u8(p + Road.attributes)
            guard let size = Size(rawValue: packed & 3),
                let priority = Priority(rawValue: (packed >> 2) & 7),
                let elevation = Elevation(rawValue: packed >> 5)
            else {
                throw FormatError("Unknown camera region type at \(index).")
            }
            // Signed Q4 heights are positive down. One enemy-only café record
            // reverses the endpoints, so sort them after conversion.
            func height(_ field: Int) -> Float { -Float(data.i8(p + field)) / 16 }
            let h0 = height(Road.firstHeight), h1 = height(Road.lastHeight)
            zones.append(
                try Self(
                    id: index, trigger: Region(data, at: p + Road.trigger), rail: Region(data, at: p + Road.rail),
                    size: size, priority: priority, elevation: elevation,
                    heights: min(h0, h1)...max(h0, h1), watchHeight: height(Road.watchHeight),
                    view: Road.view(data, at: p, index: index), cutOnEntry: flags.contains(.cutOnEntry),
                    cutOnExit: flags.contains(.cutOnExit),
                    excludeFront: !flags.contains(.allowFront), limitSky: flags.contains(.limitSky),
                    merge: flags.contains(.merge), requiresEnemy: flags.contains(.requireEnemy),
                    excludesEnemy: flags.contains(.excludeEnemy)))
        }
        throw FormatError("Unterminated camera table.")
    }
}
