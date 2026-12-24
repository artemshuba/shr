import Foundation

/// What the story of MAP0_S01 reads from the disc. A class, because a world with all of this inside would not fit the
/// stack of a test's thread.
package final class CafeTrack: Sendable {
    /// Harry wakes up and talks to Cybil. CAFE.DMS.
    package let talk: SceneTrack
    /// The Air Screamer breaks in. CAFE2.DMS.
    package let attack: SceneTrack
    package let heroKeys: HeroKeys
    package let cybil: CharacterModel
    package let events: [MapEvent]
    /// The voiced lines, the first one being message ``firstMessage``.
    package let messages: [StoryMessage]
    package let sounds: StorySounds
    package let subtitleFont: Atlas
    /// What the game asks before Harry takes something.
    package let prompts: [Prompt: StoryPrompt]
    /// The words for yes and no, in this order.
    package let answers: [String]
    package let items: [StoryItem: ItemModel]
    /// The paper map of the town, twice as fine from top to bottom as the picture of the game.
    package let townMap: DiscPicture
    /// The sixteen shapes of the broken panes.
    package let glass: DiscPicture
    /// The hints after Harry's death, in the order of the files.
    package let tips: [DiscPicture]
    /// What Harry says as the Air Screamer comes, and over its body.
    private let shouts: [Int: StoryMessage]
    /// Untimed pages by the message index that starts them.
    private let notes: [Int: [String]]

    /// The questions by their messages.
    package enum Prompt: Int, Sendable, CaseIterable {
        case healthDrink = 7, map = 60, knife = 61, flashlight = 62, radio = 65
    }

    package static let firstMessage = 16
    private static let lastMessage = 59
    /// "Hold it!" speaks up on its own, a moment before its text. XaAudio12.
    package static let shoutMessage = 44
    /// What Harry says as the radio starts, and over the dead Air Screamer.
    package static let attackMessages = 63...64, aftermathMessage = 69
    private static let townMapSize = SIMD2(320, 480), glassSize = SIMD2(64, 64), tipSize = SIMD2(320, 240)
    /// The files TIPS_E01.TIM to TIPS_E15.TIM.
    private static let tipCount = 15
    /// The last key of HB_M0S01 that a scene plays.
    private static let lastHeroKey = 1084
    private static let shoutCommand = 0x100c

    /// The commands of the talk and, after a gap, those of the attack and its aftermath.
    private enum Commands {
        static let talk = 0x14a40, talkCount = 43
        static let attack = talk + 88, attackCount = 3
    }

    init(_ library: Library, overlay: Data) throws {
        talk = try SceneTrack(library.file("ANIM/CAFE.DMS"))
        attack = try SceneTrack(library.file("ANIM/CAFE2.DMS"))
        heroKeys = try HeroKeys(bank: library.file("ANIM/HB_M0S01.ANM"), story: [HeroKeys.first...Self.lastHeroKey])
        cybil = try library.model("SIBYL")
        let events = try MapEvent.decodeCafe(overlay)
        self.events = events
        messages = try StoryMessage.timed(Self.firstMessage...Self.lastMessage, in: overlay)
        sounds = try StorySounds(
            map: library.file("SND/MAP001.VAB"), base: library.file("1ST/BASE.VAB"), cues: StorySounds.Cue.cafe)
        subtitleFont = try Atlas.subtitles(library.file("1ST/FONT16.TIM"))

        var notes = [Int: [String]]()
        for case .message(let id) in events.map(\.target) where notes[id] == nil {
            notes[id] = try StoryMessage.pages(from: id, in: overlay)
        }
        self.notes = notes

        prompts = try Dictionary(
            uniqueKeysWithValues: Prompt.allCases.map { ($0, try StoryPrompt($0.rawValue, in: overlay)) })
        answers = try StoryPrompt.answers(in: overlay)
        items = try Dictionary(
            uniqueKeysWithValues: StoryItem.allCases.map { ($0, try ItemModel($0, in: library)) })
        townMap = try library.picture("TIM/MP_0TOWN.TIM", origin: .zero, size: Self.townMapSize)
        glass = try library.picture("TIM/GLASS.TIM", origin: .zero, size: Self.glassSize)
        tips = try (1...Self.tipCount).map {
            try library.picture("TIM/TIPS_E\($0 < 10 ? "0" : "")\($0).TIM", origin: .zero, size: Self.tipSize)
        }
        let lines = Array(Self.attackMessages) + [Self.aftermathMessage]
        shouts = try Dictionary(
            uniqueKeysWithValues: lines.map { ($0, try StoryMessage.timed($0...$0, in: overlay)[0]) })
    }

    /// A voiced line outside the talk. Nil for a message that is none.
    package func shout(_ message: Int) -> StoryMessage? { shouts[message] }

    package func pages(from message: Int) -> [String] { notes[message] ?? [] }

    /// The place of a line among the voices of the map.
    package static func voice(of message: Int) -> Int {
        switch message {
        case shoutMessage: Commands.talkCount
        case ..<shoutMessage: message - firstMessage
        case ...lastMessage: message - firstMessage - 1
        case attackMessages: Commands.talkCount + 1 + message - attackMessages.lowerBound
        default: Commands.talkCount + 1 + attackMessages.count
        }
    }

    /// What the map passes to SD_Call for its voices, in the order of ``voice(of:)``.
    static func voiceCommands(_ overlay: Data) throws -> [Int] {
        func commands(at offset: Int, count: Int) throws -> [Int] {
            try overlay.check(offset, count * 2)
            return (0..<count).map { overlay.u16(offset + $0 * 2) }
        }

        return try commands(at: Commands.talk, count: Commands.talkCount) + [shoutCommand]
            + commands(at: Commands.attack, count: Commands.attackCount)
    }
}
