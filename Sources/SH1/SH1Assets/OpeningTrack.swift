import Foundation
import simd

/// PAL MAP0_S00. OPEN.DMS has one continuous camera shot and one actor.
public struct OpeningTrack: Sendable {
    package struct Key: Sendable {
        package let position, eye, target: SIMD3<Float>
        package let yaw, projection: Float

        package init(position: SIMD3<Float>, eye: SIMD3<Float>, target: SIMD3<Float>, yaw: Float, projection: Float) {
            self.position = position
            self.eye = eye
            self.target = target
            self.yaw = yaw
            self.projection = projection
        }
    }
    package let keys: [Key]
    package let messages: [Message]
    package let events: [MapEvent]
    package let footstep, ambience, alley, lockedDoor, lighter, wheel, darkness, rain: MapSound
    /// Harry's footsteps by the floor under him.
    package let steps: [CombatCue: MapSound]
    package let darknessPath: DarknessPath
    package let rainSprites: RainSprites
    package let insectSprites: InsectSprites
    package let flame: FlameSprite
    /// Untimed pages by the message index that starts them.
    private let notes: [Int: [String]]
    package let redirectText: String
    package let subtitleFont: Atlas
    let animation: Data
    static let firstMapFrame = 676
    package static let searchFrames = 926...972
    /// Harry takes out the lighter and holds it up. HARRY_M0S00_ANIM_INFOS[31].
    package static let lighterFrames = 973...993
    /// The two remarks of MapEven_CutsceneAlleyGetsDarker.
    package static let darkerMessage = 26, lighterMessage = 31

    init(
        dms d: Data, animation: Data, overlay: Data, font: Data, bank: Data, baseBank: Data, sprites: Data,
        flame: Data
    ) throws {
        try d.check(0, 44)
        let segment = d.u32(8), hero = d.u32(24), camera = 28
        try d.check(segment, 4)
        try d.check(hero, 16)
        guard d.u8(1) == 1, d.u8(2) == 1, d.u16(segment) == 0, d.u16(segment + 2) == 73,
            d[hero + 4..<hero + 8].elementsEqual("HERO".utf8),
            d.u16(camera) == 73, d.u8(camera + 2) == 0
        else {
            throw FormatError("Unexpected OPEN.DMS tracks.")
        }
        let count = d.u16(hero), holds = d.u32(hero + 8), actor = d.u32(hero + 12), lens = d.u32(camera + 12)
        try d.check(holds, d.u8(hero + 2) * 6)
        try d.check(actor, count * 12)
        try d.check(lens, 73 * 16)
        func origin(_ p: Int) -> Float { Float(Int32(bitPattern: UInt32(d.u32(p)))) }
        let base = SIMD3(origin(12), origin(16), origin(20))
        func point(_ p: Int) -> SIMD3<Float> {
            let v = SIMD3(Float(d.i16(p)), Float(d.i16(p + 2)), Float(d.i16(p + 4)))
            return (base + v) * SIMD3<Float>(1, -1, -1) / 256
        }
        var indices = Array(0...72)
        var last = -1
        for i in 0..<d.u8(hero + 2) {
            let p = holds + i * 6
            let a = d.u16(p), b = d.u16(p + 2), key = d.u16(p + 4)
            guard a > last, a <= b, b < indices.count, key == indices[a] else {
                throw FormatError("Invalid OPEN.DMS hold.")
            }
            for j in a...b { indices[j] = key }
            for j in (b + 1)..<indices.count { indices[j] -= b - a }
            last = b
        }
        keys = try indices.enumerated().map { frame, index in
            let a = actor + index * 12, c = lens + frame * 16
            guard index < count, d.i16(c + 14) > 0 else { throw FormatError("Invalid OPEN.DMS key.") }
            return Key(
                position: point(a), eye: point(c), target: point(c + 6),
                yaw: Float(d.i16(a + 8)) * .pi / 2048, projection: Float(d.i16(c + 14)))
        }
        // HB_M0S00 is a headerless continuation of HERO's 156-byte keys.
        try animation.check(0, (Self.lighterFrames.upperBound - Self.firstMapFrame + 1) * HeroAnimation.keySize)
        self.animation = animation
        subtitleFont = try Atlas(font)
        guard subtitleFont.width == 256, subtitleFont.height == 96, subtitleFont.palettes == 1 else {
            throw FormatError("Invalid PAL FONT16 atlas.")
        }
        events = try MapEvent.decodeCrashSite(overlay)
        messages = try Message.decodeOpening(overlay)
        // PAL 25 is an untimed page. It waits for the action button.
        let prompt = try Message.raw(25, in: overlay)
        guard prompt.hasSuffix("{E}") else { throw FormatError("Invalid redirect message.") }
        redirectText = String(prompt.dropLast(3))
        notes = try Self.notes(for: events, in: overlay)
        alley = try MapSound(bank: bank, cue: .alley)
        lockedDoor = try MapSound(bank: bank, cue: .lockedDoor)
        lighter = try MapSound(bank: bank, cue: .lighter)
        steps = try Dictionary(
            uniqueKeysWithValues: CombatCue.footsteps.map { ($0, try $0.sound(in: baseBank)) })
        footstep = try MapSound(bank: bank, cue: .footstep)
        ambience = try MapSound(bank: bank, cue: .ambience)
        wheel = try MapSound(bank: bank, cue: .wheel)
        darkness = try MapSound(bank: bank, cue: .darkness)
        rain = try MapSound(bank: bank, cue: .rain)
        darknessPath = try DarknessPath(overlay: overlay)
        rainSprites = try RainSprites(sprites)
        insectSprites = try InsectSprites(sprites)
        self.flame = try FlameSprite(flame)
    }
}

extension OpeningTrack {
    /// Slot 14 shows this message itself, without a ReadMessage row of its own.
    package static let deadEndMessage = 27

    /// Whether HB_M0S00 holds this key of the story.
    static func isScripted(_ frame: Int) -> Bool { searchFrames.contains(frame) || lighterFrames.contains(frame) }

    package func pages(from message: Int) -> [String] { notes[message] ?? [] }

    private static func notes(for events: [MapEvent], in overlay: Data) throws -> [Int: [String]] {
        var notes = [Int: [String]]()
        for id in [deadEndMessage, darkerMessage, lighterMessage] {
            notes[id] = try Message.pages(from: id, in: overlay)
        }
        for case .message(let id) in events.map(\.target) where notes[id] == nil {
            notes[id] = try Message.pages(from: id, in: overlay)
        }
        return notes
    }
}

extension OpeningTrack {
    package struct Message: Sendable {
        package let text: String
        package let duration: Double
        package let endsGroup: Bool

        // SLES-01514 stores absolute PS1 addresses in the MAP0_S00 message table.
        static func raw(_ id: Int, in overlay: Data) throws -> String {
            let base = MapEvent.overlayBase
            try overlay.check(0x34, 4)
            let table = overlay.u32(0x34) - base
            try overlay.check(table, (id + 1) * 4)
            let offset = overlay.u32(table + id * 4) - base
            try overlay.check(offset, 1)
            let bytes = overlay[offset...].prefix(256)
            guard let end = bytes.firstIndex(of: 0),
                let text = String(data: bytes[..<end], encoding: .ascii)
            else {
                throw FormatError("Invalid map message.")
            }
            return text
        }

        /// Untimed pages from an index through the one that ends with {E}.
        static func pages(from id: Int, in overlay: Data) throws -> [String] {
            let longestGroup = 4
            var pages = [String]()
            for index in id..<id + longestGroup {
                var text = try raw(index, in: overlay).replacingOccurrences(of: "\t", with: "")
                let isLast = text.hasSuffix("{E}")
                if isLast { text.removeLast(3) }
                guard !text.contains("{") else { throw FormatError("Unsupported control code in message \(index).") }
                pages.append(text)
                if isLast { return pages }
            }
            throw FormatError("Unterminated message \(id).")
        }

        static func decodeOpening(_ overlay: Data) throws -> [Message] {
            try (16...24).map { id in
                let raw = try raw(id, in: overlay)
                guard raw.hasPrefix("{J0("), let close = raw.range(of: ")}"),
                    let seconds = Double(raw[..<close.lowerBound].dropFirst(4)),
                    seconds >= 1.0 / 4096, seconds <= Double(Int32.max) / 4096
                else {
                    throw FormatError("Invalid opening message \(id).")
                }
                var text = String(raw[close.upperBound...]).replacingOccurrences(of: "\t", with: "")
                let endsGroup = text.hasSuffix("{E}")
                if endsGroup { text.removeLast(3) }
                return Message(text: text, duration: seconds, endsGroup: endsGroup)
            }
        }
    }
}
