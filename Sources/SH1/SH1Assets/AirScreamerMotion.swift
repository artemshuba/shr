import Foundation

/// Outdoor Air Screamer and Night Flutter share BIRD.ANM. The café
/// overlay replaces several controllers, so bind practice to MAP2_S00.
package enum AirScreamerMotion: Int, CaseIterable, Sendable {
    case standBite = 1, hoverBite, scratch, standFall, death
    case standRecoil, hoverRecoil, glideRecoil, injuredBite
    case hoverFall, glideFall, throes, biteStart, biteEnd
    case glideToHover, land, glide, hoverToGlide, hover
    case injuredFall, injuredHover, takeOff, standing, launch, walk, stunned, steadyHover

    package enum Rate: Equatable, Sendable {
        case fixed(Int)  // Q12 keys per second
        case pose, movement

        fileprivate func matches(_ data: Data, at row: Int) -> Bool {
            let value = data.u32(row + 8)
            switch self {
            case .fixed(let speed): return data.u8(row + 5) == 0 && value == speed
            case .pose: return data.u8(row + 5) == 1 && value == 0x800e3bc4
            case .movement: return data.u8(row + 5) == 1 && value == 0x800e3c80
            }
        }
    }

    package struct Track: Sendable {
        package let keys: ClosedRange<Int>
        package let link, rate: Rate
        package let next: AirScreamerMotion?

        fileprivate init(_ keys: ClosedRange<Int>, _ link: Rate, _ rate: Rate, _ next: AirScreamerMotion? = nil) {
            self.keys = keys
            self.link = link
            self.rate = rate
            self.next = next
        }
    }

    // sharedData_800CAA98_0_s01. Row zero has two sentinel keys.
    // Unknown animation 28 has no record. Never use either as a pose.
    package var track: Track {
        func fixed(_ rate: Double) -> Rate { .fixed(Int(rate * 4096)) }
        return switch self {
        case .standBite: Track(0...11, fixed(10), fixed(20), .standing)
        case .hoverBite: Track(12...25, fixed(15), fixed(15), .hover)
        case .scratch: Track(26...55, fixed(30), fixed(25), .glide)
        case .standFall: Track(56...80, fixed(15), fixed(15), .stunned)
        case .death: Track(81...99, fixed(10), fixed(10), .stunned)
        case .standRecoil: Track(100...114, fixed(30), fixed(20), .standing)
        case .hoverRecoil: Track(115...129, fixed(30), fixed(20), .hover)
        case .glideRecoil: Track(130...153, fixed(30), fixed(25), .glide)
        case .injuredBite: Track(154...171, fixed(30), fixed(24), .injuredHover)
        case .hoverFall: Track(172...189, fixed(10), .movement, .stunned)
        case .glideFall: Track(190...230, fixed(10), .movement, .stunned)
        case .throes: Track(231...242, fixed(10), fixed(10), .stunned)
        case .biteStart: Track(243...272, fixed(5), fixed(10), .biteEnd)
        case .biteEnd: Track(273...302, fixed(1.5), fixed(10))
        case .glideToHover: Track(303...314, .pose, .pose, .hover)
        case .land: Track(315...339, fixed(30), .movement, .walk)
        case .glide: Track(340...352, .pose, .movement)
        case .hoverToGlide: Track(353...364, fixed(30), fixed(20), .glide)
        case .hover: Track(365...376, .pose, .movement)
        case .injuredFall: Track(377...383, fixed(10), fixed(10), .stunned)
        case .injuredHover: Track(384...407, fixed(15), .movement)
        case .takeOff: Track(408...432, fixed(30), fixed(20), .hover)
        case .standing: Track(433...447, fixed(10), .pose)
        case .launch: Track(448...482, .pose, .pose, .glide)
        case .walk: Track(483...523, fixed(30), .movement)
        case .stunned: Track(96...99, fixed(1.5), .movement)
        case .steadyHover: Track(365...376, fixed(30), .movement)
        }
    }

    static func validate(_ map: Data) throws {
        let start = 0x1390, table = 0x253d8
        try map.check(0, 0x254f4)
        guard map.u32(0x1a0) == 0x800d3c58, map.u32(0x1a4) == map.u32(0x1a0),
            map.u32(start) == 0x800446e8, map.u32(start + 16) == 0x8004457c,
            map.u32(start + 12) == 0xffffffff, map.u32(start + 28) == 0xffffffff
        else {
            throw FormatError("Unexpected MAP2_S00 Air Screamer header.")
        }
        for motion in allCases {
            let t = motion.track, status = 2 * motion.rawValue
            let row = start + status * 16
            let next = t.next.map { $0.rawValue * 2 } ?? 255
            guard map.u32(row) == 0x800446e8, map.u8(row + 4) == status, map.u8(row + 6) == status + 1,
                t.link.matches(map, at: row), map.u16(row + 12) == 65535, map.u16(row + 14) == t.keys.lowerBound,
                map.u32(row + 16) == (t.next == nil ? 0x8004457c : 0x80044434),
                map.u8(row + 20) == status + 1, map.u8(row + 22) == next, t.rate.matches(map, at: row + 16),
                map.u16(row + 28) == t.keys.lowerBound, map.u16(row + 30) == t.keys.upperBound
            else {
                throw FormatError("Unexpected Air Screamer animation pair \(motion.rawValue).")
            }
        }

        // All 52 functions occur in control order. Slots 46–51 are
        // eight-byte return stubs in the street overlay.
        var previous = 0
        for i in 0..<52 {
            let offset = map.u32(table + 4 * i) - MapEvent.overlayBase
            guard offset > previous, (0xa178...0x128bc).contains(offset), offset.isMultiple(of: 4),
                i < 46 || (map.u32(offset) == 0x03e00008 && map.u32(offset + 4) == 0)
            else {
                throw FormatError("Unexpected Air Screamer control slot \(i).")
            }
            previous = offset
        }
        for axis in 0..<3 {
            guard map.u32(0x254d8 + axis * 4) == AirPose.Scale.large.rawValue,
                map.u32(0x254e8 + axis * 4) == AirPose.Scale.small.rawValue
            else {
                throw FormatError("Unexpected Air Screamer scale vector.")
            }
        }
        try AirScreamerPoint.validate(map)
    }
}

/// The five lists at +0xd48 end with a joint of -1. Offsets are in
/// each joint's Q8 space. Both claw segments contribute to one strike.
package struct AirScreamerPoint: Sendable {
    package let joint: Int
    package let offset: SIMD3<Int>

    private init(_ joint: Int, _ offset: SIMD3<Int> = .zero) {
        self.joint = joint
        self.offset = offset
    }

    package static let head = Self(10, [0, 0, -51])
    package static let beak = [Self(11, [0, 10, -25]), Self(11, [0, 30, -76])]
    package static let claw8 = [Self(8), Self(8, [0, 0, 64])]
    package static let claw5 = [Self(5), Self(5, [0, 0, -64])]
    package static let body = [1, 3, 6, 4, 7, 9, 12, 14, 16].map { Self($0) }

    fileprivate static func validate(_ map: Data) throws {
        var offset = 0x12e8
        for (i, points) in [[head], beak, claw8, claw5, body].enumerated() {
            guard map.u32(0x20d8 + i * 4) == MapEvent.overlayBase + offset else {
                throw FormatError("Unexpected Air Screamer point list \(i).")
            }
            for point in points {
                let v = SIMD3(map.i16(offset), map.i16(offset + 2), map.i16(offset + 4))
                guard map.i16(offset + 6) == point.joint, v == point.offset else {
                    throw FormatError("Unexpected Air Screamer joint \(point.joint).")
                }
                offset += 8
            }
            guard map.i16(offset + 6) == -1 else { throw FormatError("Unterminated Air Screamer point list.") }
            offset += 8
        }
    }
}

/// The packed state is read from the incoming key. It can still describe
/// a grounded shape while the new pose is already taking off.
package struct AirFrames: Sendable {
    package enum Shape: Int, Sendable {
        case ignored, standing, hovering, gliding, down
    }
    package struct Preset: Sendable, Equatable {
        package let bottom, radius: Int
    }
    package struct Key: Sendable {
        package let flags: Int
        package var shape: Shape {
            if flags & 1 != 0 { return .down }
            if flags & 2 == 0 { return .standing }
            return flags & 64 == 0 ? .hovering : .gliding
        }
    }

    package struct Ceiling: Sendable {
        package let x, z: ClosedRange<Int>
        package let height: Int
    }

    /// `collisionTriggers` of any map. Most maps have none.
    package static func ceilings(_ overlay: Data) throws -> [Ceiling] {
        // MAP0_S00 header has one additional word before the trigger list.
        let start = 0xd30
        // More than any map has.
        let limit = 256
        var result: [Ceiling] = []
        for i in 0..<limit {
            try overlay.check(start + 4 * i, 4)
            let word = overlay.u32(start + 4 * i)
            if word & 1 != 0 { return result }

            func signed(_ shift: Int) -> Int { ((((word >> shift) + 512) & 1023) - 512) << 12 }
            let x = signed(1), z = signed(11)
            let width = ((word >> 21) & 15) << 12, depth = ((word >> 25) & 15) << 12
            result.append(Ceiling(x: x...(x + width), z: z...(z + depth), height: -6144 - (word >> 29) * 2048))
        }
        throw FormatError("Unterminated street trigger list.")
    }

    private let glide: [Int]
    package func glideSpeed(angle: Int, speed: Int, turn: Int) -> Int {
        let bank = abs(angle) <= 512 ? 0 : (abs(angle) <= 1536 ? 1 : 2)
        return glide[bank * 16 + (speed & 3) * 4 + (turn & 3)]
    }

    package struct Drive: Sendable {
        package let speed, acceleration: Int
    }
    package struct Sound: Sendable {
        package let cue: CombatCue
        package let volume: Int
    }
    package let sounds: [Sound]
    /// The same requests with the cries that the Night Flutter's maps load.
    package let nightSounds: [Sound]
    package let drive: [Drive]
    private let keys: [Key]
    private let next, current: [Preset]

    init(_ data: Data) throws {
        try data.check(0, 0x254d8)
        // sharedData_800CAA98_0_s01.sfxVolumes_CE8. Several
        // slots share a base-bank sound but request different volumes.
        sounds = try (0..<11).map { i in
            let row = 0x2078 + i * 4
            guard let cue = CombatCue(rawValue: data.u16(row)),
                cue.rawValue == [1313, 1316, 1376, 1377, 1378, 1379, 1380, 1381, 1382, 1383, 1316][i],
                data.u16(row + 2) <= 255
            else { throw FormatError("Invalid BIRD sound record.") }
            return Sound(cue: cue, volume: data.u8(row + 2))
        }
        nightSounds = sounds.map { Sound(cue: $0.cue.nocturnal, volume: $0.volume) }
        glide = (0..<48).map { data.u8(0x254a8 + $0) }
        guard glide.allSatisfy({ (8...10).contains($0) }) else { throw FormatError("Invalid BIRD glide table.") }
        drive = try (0..<39).map { index in
            let row = 0x1710 + index * 8
            let speed = Int(Int32(truncatingIfNeeded: data.u32(row)))
            let acceleration = data.u32(row + 4)
            guard abs(speed) <= 81920, (1...40960).contains(acceleration) else {
                throw FormatError("Invalid BIRD motion profile.")
            }
            return Drive(speed: speed, acceleration: acceleration)
        }
        keys = try (0..<524).map { index in
            let flags = data.u32(0x1848 + index * 4)
            guard flags <= 255 else { throw FormatError("Invalid BIRD frame flags.") }
            return Key(flags: flags)
        }
        func table(at start: Int) throws -> [Preset] {
            try (0..<5).map { index in
                let base = start + index * 4
                let bottom = data.i16(base), radius = data.i16(base + 2)
                guard (-4096...0).contains(bottom), (0...4096).contains(radius),
                    (index == 0) == (radius == 0)
                else { throw FormatError("Invalid BIRD collision preset.") }
                return Preset(bottom: bottom, radius: radius)
            }
        }
        current = try table(at: 0x20ec)
        next = try table(at: 0x2100)
    }

    package subscript(_ key: Int) -> Key { keys[key] }
    package func preset(_ shape: Shape, moving: Bool) -> Preset {
        (moving ? current : next)[shape.rawValue]
    }
}
