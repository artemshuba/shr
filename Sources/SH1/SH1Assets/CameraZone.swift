import Foundation
import simd

/// One camera road of a map, converted at the disc boundary to scene metres
/// (+Y up, -Z forward). The switch region follows Harry, the rail limits the eye.
package struct CameraZone: Sendable {
    package struct Region: Sendable {
        package let low, high: SIMD2<Float>

        fileprivate init(low: SIMD2<Float>, high: SIMD2<Float>) {
            self.low = low
            self.high = high
        }

        /// A few records of the later maps have two bounds the wrong way round. They stay so.
        fileprivate init(_ data: Data, at p: Int) {
            // Signed Q4 bounds are stored X min/max, then Z min/max.
            // Reversing Z also swaps its lower and upper endpoints.
            let minX = data.i16(p), maxX = data.i16(p + 2)
            let minZ = data.i16(p + 4), maxZ = data.i16(p + 6)
            low = SIMD2(Float(minX), -Float(maxZ)) / 16
            high = SIMD2(Float(maxX), -Float(minZ)) / 16
        }
    }

    package enum Size: Int, Sendable { case tiny, small, wide, outdoor }
    package enum Priority: Int, Sendable { case road, effect, event }
    package enum Elevation: Int, Sendable { case chase, settle, distance, bounded }
    package enum View: Sendable {
        case chase
        case settle(from: Float, to: Float)
        case fixed(yaw: Float, pitch: Float)
        /// Over Harry's shoulder. One road in the last chapter has it.
        case shoulder
    }

    /// Where the even light of a room by day comes from, `e_LensFlareType`.
    package enum Sun: Int, Sendable {
        /// Only the light that is everywhere is left.
        case none
        /// The flashlight on Harry's chest.
        case harry
        /// High up, on the four sides of the world.
        case first, second, third, fourth

        /// The way of the light. Nil if it does not come from a side of the world.
        package var direction: SIMD3<Float>? {
            let yaw: Float
            switch self {
            case .none, .harry: return nil
            case .first: yaw = 195
            case .second: yaw = -75
            case .third: yaw = 15
            case .fourth: yaw = 105
            }

            return MapLamp.direction(pitch: -20 * .pi / 180, yaw: yaw * .pi / 180)
        }
    }

    /// vcNullNearRoad. Follows Harry wherever the map has no road within 20 metres.
    package static let open = Self(
        id: -1, trigger: Region(low: [-480, -480], high: [480, 480]),
        rail: Region(low: [-480, -480], high: [480, 480]),
        size: .wide, priority: .road, elevation: .bounded, lowest: -6, highest: 6, watchHeight: -0.5, view: .chase,
        cutOnEntry: false, cutOnExit: false, excludeFront: true, limitSky: false, merge: false, requiresEnemy: false,
        excludesEnemy: false, sun: .none)

    /// The place in the table of the map.
    package let id: Int
    package let trigger, rail: Region
    package let size: Size
    package let priority: Priority
    package let elevation: Elevation
    /// Metres above the map's zero. One café road for fights has the two the wrong way round, as on the disc.
    package let lowest, highest: Float
    package let watchHeight: Float
    package let view: View
    package let cutOnEntry, cutOnExit, excludeFront, limitSky, merge: Bool
    package let requiresEnemy, excludesEnemy: Bool
    package let sun: Sun

    /// Whether this is ``open``, not a road of the map.
    package var isOpen: Bool { id < 0 }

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
        static let lowest = 18, highest = 19, watchHeight = 20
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
            case 3: return .shoulder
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
            guard let sun = Sun(rawValue: data.u8(p + Road.movement) & 15) else {
                throw FormatError("Unknown light of a camera road at \(index).")
            }
            // Signed Q4 heights are positive down.
            func height(_ field: Int) -> Float { -Float(data.i8(p + field)) / 16 }
            zones.append(
                try Self(
                    id: index, trigger: Region(data, at: p + Road.trigger), rail: Region(data, at: p + Road.rail),
                    size: size, priority: priority, elevation: elevation,
                    lowest: height(Road.lowest), highest: height(Road.highest), watchHeight: height(Road.watchHeight),
                    view: Road.view(data, at: p, index: index), cutOnEntry: flags.contains(.cutOnEntry),
                    cutOnExit: flags.contains(.cutOnExit),
                    excludeFront: !flags.contains(.allowFront), limitSky: flags.contains(.limitSky),
                    merge: flags.contains(.merge), requiresEnemy: flags.contains(.requireEnemy),
                    excludesEnemy: flags.contains(.excludeEnemy), sun: sun))
        }
        throw FormatError("Unterminated camera table.")
    }
}
