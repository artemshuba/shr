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
    package let messages: [StoryMessage]
    /// What Harry says to the sight in the courtyard. PAL 28 and 29.
    package let nightmareMessages: [StoryMessage]
    package let events: [MapEvent]
    package let sounds: StorySounds
    package let darknessPath: DarknessPath
    package let rainSprites: RainSprites
    package let insectSprites: InsectSprites
    package let flame: FlameSprite
    /// Untimed pages by the message index that starts them.
    private let notes: [Int: [String]]
    package let redirectText: String
    package let subtitleFont: Atlas
    package let heroKeys: HeroKeys
    /// The pictures of OPEN.DMS.
    private static let pictures = 0...72
    package static let searchFrames = 926...972
    /// Harry takes out the lighter and holds it up. HARRY_M0S00_ANIM_INFOS[31].
    package static let lighterFrames = 973...993
    /// The two remarks of MapEven_CutsceneAlleyGetsDarker.
    package static let darkerMessage = 26, lighterMessage = 31
    /// The first timed line of the map, and the first of the two in the nightmare.
    package static let firstMessage = 16, nightmareMessage = 28

    init(
        dms: Data, animation: Data, overlay: Data, texts: MapMessages, font: Data, bank: Data, baseBank: Data,
        sprites: Data, flame: Data
    ) throws {
        let scene = try SceneTrack(dms)
        keys = try Self.pictures.map { picture in
            guard let harry = scene.place(of: "HERO", at: picture * 4096) else {
                throw FormatError("Harry is not in OPEN.DMS.")
            }

            let shot = scene.shot(at: picture * 4096)
            return Key(
                position: harry.position, eye: shot.eye, target: shot.target, yaw: harry.yaw,
                projection: shot.projection)
        }
        heroKeys = try HeroKeys(bank: animation, story: [Self.searchFrames, Self.lighterFrames])
        subtitleFont = try .subtitles(font)
        events = try MapEvent.decodeCrashSite(overlay)
        messages = try StoryMessage.timed(Self.firstMessage...24, in: texts)
        nightmareMessages = try StoryMessage.timed(Self.nightmareMessage...29, in: texts)
        // PAL 25 is an untimed page. It waits for the action button.
        let prompt = try texts.text(at: texts[25])
        guard prompt.hasSuffix("{E}") else { throw FormatError("Invalid redirect message.") }
        redirectText = String(prompt.dropLast(3))
        notes = try Self.notes(for: events, in: texts)
        sounds = try StorySounds(map: bank, base: baseBank, cues: StorySounds.Cue.crashSite)
        darknessPath = try DarknessPath(overlay: overlay)
        rainSprites = try RainSprites(sprites)
        insectSprites = try InsectSprites(sprites)
        self.flame = try FlameSprite(flame)
    }
}

extension OpeningTrack {
    /// Slot 14 shows this message itself, without a ReadMessage row of its own.
    package static let deadEndMessage = 27
    /// The place of the first line of the nightmare among the voices of the map. Three of the sighting come first.
    package static let firstNightmareVoice = 3

    package func pages(from message: Int) -> [String] { notes[message] ?? [] }

    /// What both scenes pass to SD_Call for their voices, in the English PAL overlay.
    static func voiceCommands(_ overlay: Data) throws -> [Int] {
        let sighting = 0x800e1834 - MapEvent.overlayBase, nightmare = sighting + 12
        try overlay.check(sighting, 16)
        return [sighting, sighting + 2, sighting + 4, nightmare, nightmare + 2].map { overlay.u16($0) }
    }

    private static func notes(for events: [MapEvent], in texts: MapMessages) throws -> [Int: [String]] {
        var notes = [Int: [String]]()
        for id in [deadEndMessage, darkerMessage, lighterMessage] {
            notes[id] = try StoryMessage.pages(from: id, in: texts)
        }
        for case .message(let id) in events.map(\.target) where notes[id] == nil {
            notes[id] = try StoryMessage.pages(from: id, in: texts)
        }
        return notes
    }
}
