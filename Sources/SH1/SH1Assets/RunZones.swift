import Foundation
import simd

/// How fast Harry runs in the parts of a map. Map_SpeedZoneTypeGet.
package struct RunZones: Sendable {
    /// `e_SpeedZoneType`. Where zones overlap, the fastest one counts.
    package enum Pace: Int, Comparable, Sendable {
        case slow, normal, fast

        /// Q12 metres per second, GET_MOVE_SPEED.
        package var limit: Int {
            switch self {
            case .slow: 14336
            case .normal: 16384
            case .fast: 20480
            }
        }

        package static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
    }

    /// `s_SpeedZone`
    private struct Zone {
        static let size = 10

        let pace: Pace
        /// In 1/16 m on the axes of the disc.
        let x, z: ClosedRange<Float>
    }

    /// The first map, which has no zones.
    package static let normal = Self(zones: [], outside: .normal)
    /// `s_MapInfo.speedZones`
    private static let pointer = 12
    /// More than any area has.
    private static let limit = 64
    private static let unitsPerMetre: Float = 16

    private let zones: [Zone]
    private let outside: Pace

    private init(zones: [Zone], outside: Pace) {
        self.zones = zones
        self.outside = outside
    }

    /// - Parameter row: The offset of the area in MAP_INFOS.
    init(row: Int, in program: GameProgram) throws {
        let data = program.data
        try data.check(row + Self.pointer, 4)

        let address = data.u32(row + Self.pointer)
        var zones = [Zone]()
        if address != 0 {
            let start = program.offset(of: address)
            for index in 0..<Self.limit {
                let zone = start + index * Zone.size
                try data.check(zone, Zone.size)
                guard let pace = Pace(rawValue: Int(Int8(bitPattern: UInt8(data.u8(zone))))) else { break }

                let edges = (1...4).map { Float(data.i16(zone + $0 * 2)) }
                guard edges[0] <= edges[1], edges[2] <= edges[3] else { throw FormatError("Unknown speed zone.") }

                zones.append(Zone(pace: pace, x: edges[0]...edges[1], z: edges[2]...edges[3]))
            }
        }
        self.init(zones: zones, outside: .slow)
    }

    /// - Parameter point: Metres on the axes of the renderer.
    package func pace(at point: SIMD2<Float>) -> Pace {
        let x = point.x * Self.unitsPerMetre, z = -point.y * Self.unitsPerMetre
        return zones.reduce(outside) { pace, zone in
            zone.x.contains(x) && zone.z.contains(z) ? max(pace, zone.pace) : pace
        }
    }
}
