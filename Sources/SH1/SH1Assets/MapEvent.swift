import Foundation

/// One row of a map's event table. Parameters are scoped to their system state.
package struct MapEvent: Sendable {
    package enum Callback: Int, Sendable {
        case wake = 2, west, center, east, spotted
        case redirectSouth, redirectEast, redirectWest, redirectDiagonal, alley, sideAlley
        case darkness, deadEnd, nightmare, collapse
        case lockedDoor = 0
    }
    /// The functions that MAP0_S01 calls, by their slots.
    package enum CafeCallback: Int, Sendable {
        /// One of the two health drinks.
        case drink = 2
        /// Harry wakes up and talks to Cybil.
        case awakening
        /// The Air Screamer breaks in.
        case attack = 5
        case knife, flashlight, map, radio
        /// What Harry says over the dead Air Screamer.
        case aftermath = 11
    }

    package enum Target: Equatable, Sendable {
        case callback(Callback)
        case cafe(CafeCallback)
        /// A function of any other map, by its slot. ``MapCode`` knows what it does.
        case function(Int)
        case movie(Int)
        case setFlag
        /// Moves Harry to another room of the same map.
        case room(RoomEntry)
        /// Shows untimed pages from this message on.
        case message(Int)
        /// Loads another map. The entry is where Harry then stands in it.
        case map(Int, entry: RoomEntry, sound: MapSound)
        /// Opens the save menu at one of the places of ``SaveTexts``.
        case save(place: Int)
    }
    /// What a door sounds like, a row of SFX_PAIRS. See ``GameProgram/doorSounds(_:)``.
    package struct MapSound: RawRepresentable, Hashable, Sendable {
        package static let silent = Self(rawValue: 0)
        /// Sound 1309 as Harry leaves and 1310 once he is there.
        package static let door = Self(rawValue: 1)
        /// Sound 1354 as Harry leaves. The rooms of MAP0_S00 use no other.
        package static let gate = Self(rawValue: 4)

        package let rawValue: Int

        package init(rawValue: Int) { self.rawValue = rawValue }
    }
    package enum Activation: Int, Sendable {
        case automatic = 0, exclusive = 1, button = 2
        /// Harry uses a thing from his inventory.
        case item = 3
    }
    package enum Trigger: Sendable {
        case tick
        case box(center: SIMD2<Float>, radii: SIMD2<Float>)
        case strip(center: SIMD2<Float>, heading: Int, halfWidth: Int)
        /// A thing within reach that Harry looks at.
        case near(center: SIMD2<Float>)
        /// A line on the front of a thing, half a metre before Harry. The angle has 256 to a turn, half the width
        /// 16 to a metre.
        case facing(center: SIMD2<Float>, heading: Int, halfWidth: Int)

        /// Where Harry looks when he stands right before a ``facing(center:heading:halfWidth:)`` line.
        package var normal: SIMD2<Float>? {
            guard case .facing(_, let heading, _) = self else { return nil }

            let angle = Float(heading) * .pi / 128
            return [-sin(angle), cos(angle)]
        }
    }
    package let row: Int
    package let requiredFlag, completeFlag, transitionFlags: Int
    package let target: Target
    package let trigger: Trigger
    package let activation: Activation
    /// The thing that Harry has to use here, for ``Activation/item``.
    package var requiredItem: Int?
    /// What the door of a ``Target/room(_:)`` sounds like.
    package var sound = MapSound.silent
    /// The song of the room behind the door. Zero keeps the one that plays.
    package var song = 0

    /// The slot of the function that the row runs. Nil for a row that needs none.
    package var slot: Int? {
        if case .function(let slot) = target { slot } else { nil }
    }

    /// What the door to another room or map sounds like.
    package var doorSound: MapSound {
        if case let .map(_, _, sound) = target { sound } else { sound }
    }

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
        case .cafe(let slot): slot.rawValue <= Self.lastDarkParameter
        case .function(let slot): slot <= Self.lastDarkParameter
        case .movie(let id): id <= Self.lastDarkParameter
        case .save(let place): place <= Self.lastDarkParameter
        }
    }

    /// Whether the row is over for good once its flag is set. Event_Update still opens doors and shows pages whose
    /// flag marks a place on the paper map.
    package var endsWithFlag: Bool {
        completeFlag < Self.firstMapMark || activation == .exclusive || target == .setFlag
    }

    /// Whether the picture stays black after a movie, until a scene shows it again: AreaTransitionFlag_SkipFadeIn.
    package var staysBlack: Bool { transitionFlags & 2 != 0 }

    static let overlayBase = 0x800cb370

    private static let lastDarkParameter = 1
    /// Flags from here on mark places on the paper maps: EventFlag_MapMark_Begin.
    private static let firstMapMark = 867

    private static let rowSize = 12
    /// The activation of the row that ends a table.
    private static let terminator = 15

    /// The table of MAP0_S00.
    static func decodeCrashSite(_ data: Data) throws -> [Self] {
        let rows = try decode(data) { Callback(rawValue: $0).map { .callback($0) } }
        guard !rows.isEmpty else { throw FormatError("Empty event table.") }

        return rows
    }

    /// The table of MAP0_S01.
    static func decodeCafe(_ data: Data) throws -> [Self] {
        try decode(data) { CafeCallback(rawValue: $0).map { .cafe($0) } }
    }

    /// The table of any map. Its functions stay numbers, and it can be empty.
    static func decode(_ data: Data) throws -> [Self] {
        try data.check(0x28, 4)
        return data.u32(0x28) == 0 ? [] : try decode(data) { .function($0) }
    }

    /// - Parameter callback: What a slot of the map's own functions stands for.
    private static func decode(_ data: Data, callback: (Int) -> Target?) throws -> [Self] {
        try data.check(0x20, 12)
        let points = data.u32(0x20) - overlayBase
        var rows = [Self](), row = data.u32(0x28) - overlayBase
        while true {
            try data.check(row, rowSize)
            guard data.u8(row + 4) & 15 != terminator else { break }

            rows.append(try Self(data, at: row, index: rows.count, points: points, callback: callback))
            row += rowSize
        }
        return rows
    }

    fileprivate static func target(
        of behavior: Int, in data: Data, points: Int, origin: Int, callback: (Int) -> Target?
    ) throws -> Target {
        let parameter = behavior >> 5 & 0xff
        func entry() throws -> RoomEntry {
            try RoomEntry(
                data, point: points + parameter * 12, origin: origin, hasDoorCamera: behavior >> 24 & 1 != 0)
        }

        switch behavior & 31 {
        case 4: return .movie(parameter)
        case 5: return .map(behavior >> 25, entry: try entry(), sound: try sound(of: behavior))
        case 6: return .room(try entry())
        case 7: return .message(parameter)
        // SysState_SaveMenu0 and SysState_SaveMenu1 run the same function.
        case 8, 9: return .save(place: parameter)
        case 10:
            guard let target = callback(parameter) else { throw FormatError("Invalid event callback.") }

            return target
        case 11: return .setFlag
        default: throw FormatError("Unsupported event system state.")
        }
    }

    fileprivate static func sound(of behavior: Int) throws -> MapSound {
        let pair = behavior >> 19 & 31
        guard pair < GameProgram.soundPairCount else { throw FormatError("Unsupported sound of a door.") }

        return MapSound(rawValue: pair)
    }

    fileprivate static func trigger(_ data: Data, at row: Int, points: Int) throws -> Trigger {
        let type = data.u8(row + 4) & 15
        if type == 0 { return .tick }

        let point = points + data.u8(row + 5) * 12
        try data.check(points, 12)
        try data.check(point, 12)
        let center = SIMD2(Float(data.i32(point)), -Float(data.i32(point + 8))) / 4096
        let first = data.u8(point + 6), second = data.u8(point + 7)
        switch type {
        case 1: return .box(center: center, radii: SIMD2(Float(first), Float(second)) / 4)
        case 2: return .near(center: center)
        case 3: return .facing(center: center, heading: first, halfWidth: second)
        case 4: return .strip(center: center, heading: first, halfWidth: second)
        default: throw FormatError("Unsupported event trigger.")
        }
    }
}

// The rows of tests come from the memberwise initializer.
extension MapEvent {
    fileprivate init(_ data: Data, at row: Int, index: Int, points: Int, callback: (Int) -> Target?) throws {
        guard let activation = Activation(rawValue: data.u8(row + 4) >> 4) else {
            throw FormatError("Unsupported event activation.")
        }

        let behavior = data.u32(row + 8)
        self.row = index
        requiredFlag = data.i16(row)
        completeFlag = data.i16(row + 2)
        transitionFlags = behavior >> 13 & 63
        target = try Self.target(
            of: behavior, in: data, points: points, origin: points + data.u8(row + 5) * 12, callback: callback)
        trigger = try Self.trigger(data, at: row, points: points)
        self.activation = activation
        requiredItem = activation == .item ? data.u8(row + 6) : nil
        guard case .room = target else { return }

        sound = try Self.sound(of: behavior)
        song = behavior >> 25
    }
}
