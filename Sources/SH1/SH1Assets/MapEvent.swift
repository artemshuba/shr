import Foundation

/// One PAL MAP0_S00 row. Parameters are scoped to their system state.
package struct MapEvent: Sendable {
    package enum Callback: Int, Sendable {
        case wake = 2, west, center, east, spotted
        case redirectSouth, redirectEast, redirectWest, redirectDiagonal, alley, sideAlley
        case darkness, deadEnd, nightmare, collapse
        case lockedDoor = 0
    }
    package enum Target: Equatable, Sendable {
        case callback(Callback)
        case movie(Int)
        case setFlag
        /// Moves Harry to another room of the same map.
        case room(RoomEntry)
        /// Shows untimed pages from this message on.
        case message(Int)
        /// Loads another map. Parameter is one of its own points.
        case map(Int, point: Int)
    }
    package enum Activation: Int, Sendable {
        case automatic = 0, exclusive = 1, button = 2
    }
    package enum Trigger: Sendable {
        case tick
        case box(center: SIMD2<Float>, radii: SIMD2<Float>)
        case strip(center: SIMD2<Float>, heading: Int, halfWidth: Int)
        case facing(center: SIMD2<Float>, normal: SIMD2<Float>, radius: Float)
    }
    package let row: Int
    package let requiredFlag, completeFlag, transitionFlags: Int
    package let target: Target
    package let trigger: Trigger
    package let activation: Activation

    package var callback: Callback? {
        guard case let .callback(slot) = target else { return nil }
        return slot
    }

    /// Whether the action button reaches this row in the dark. Event_Update passes over everything there except doors
    /// between rooms, other maps and parameters up to 1.
    package var worksInDark: Bool {
        switch target {
        case .room, .map, .setFlag: true
        case .message(let id): id <= Self.lastDarkParameter
        case .callback(let slot): slot.rawValue <= Self.lastDarkParameter
        case .movie(let id): id <= Self.lastDarkParameter
        }
    }

    static let overlayBase = 0x800cb370

    private static let lastDarkParameter = 1

    /// Rows up to the terminator, the whole MAP0_S00 table.
    private static let rowCount = 71
    private static let rowSize = 12

    static func decodeCrashSite(_ data: Data) throws -> [Self] {
        try data.check(0x20, 12)
        let points = data.u32(0x20) - overlayBase
        let events = data.u32(0x28) - overlayBase
        try data.check(events, rowCount * rowSize)
        return try (0..<rowCount).map { index in
            let p = events + index * rowSize, behavior = data.u32(p + 8)
            guard let activation = Activation(rawValue: data.u8(p + 4) >> 4) else {
                throw FormatError("Unsupported crash site activation.")
            }
            let target: Target
            let parameter = behavior >> 5 & 0xff
            switch behavior & 31 {
            case 11: target = .setFlag
            case 5: target = .map(behavior >> 25, point: parameter)
            case 6:
                let entry = try RoomEntry(
                    data, point: points + parameter * 12, sound: behavior >> 19 & 31,
                    hasDoorCamera: behavior >> 24 & 1 != 0)
                target = .room(entry)
            case 7: target = .message(parameter)
            case 4:
                target = .movie(parameter)
            case 10:
                guard let callback = Callback(rawValue: parameter) else {
                    throw FormatError("Invalid crash site callback.")
                }
                target = .callback(callback)
            default:
                throw FormatError("Unsupported crash site system state.")
            }
            let trigger: Trigger
            let type = data.u8(p + 4) & 15
            if type == 0 {
                trigger = .tick
            } else {
                let q = points + data.u8(p + 5) * 12
                try data.check(points, 12)
                try data.check(q, 12)
                func coordinate(_ i: Int) -> Float { Float(Int32(bitPattern: UInt32(data.u32(i)))) / 4096 }
                let center = SIMD2(coordinate(q), -coordinate(q + 8))
                let a = Float(data.u8(q + 6)), b = Float(data.u8(q + 7))
                switch type {
                case 1: trigger = .box(center: center, radii: SIMD2(a, b) / 4)
                case 4:
                    trigger = .strip(center: center, heading: data.u8(q + 6), halfWidth: data.u8(q + 7))
                case 3:
                    let angle = a * .pi / 128
                    trigger = .facing(center: center, normal: [-sin(angle), cos(angle)], radius: b / 16)
                default: throw FormatError("Unsupported crash site trigger.")
                }
            }
            return Self(
                row: index, requiredFlag: data.i16(p), completeFlag: data.i16(p + 2),
                transitionFlags: behavior >> 13 & 63, target: target,
                trigger: trigger, activation: activation)
        }
    }
}
