import SH1Assets

/// Event_PaperMapTake: a paper map covers the picture while the game asks whether Harry takes it.
///
/// The steps keep the numbers of the original. The café has one of its own, ``MapTakeScene``.
struct PaperMapScene: Sendable {
    enum Effect: Equatable, Sendable {
        case fade(BlackScreen.Fade)
        case take
        case leave
    }

    private enum Step { static let taken = 4, declined = 5 }

    /// A value of `e_PaperMapIdx`.
    let map: Int
    /// The event flag of the thing.
    let flag: Int
    private var steps = EventSteps()
    private(set) var reader: PromptReader
    /// What the last tick asked for.
    private(set) var effects = [Effect]()
    private(set) var sound: StorySounds.Cue?

    var isAsking: Bool { steps.main == 3 }
    /// Nil while the world still shows.
    var picture: StoryPicture? { (3...Step.declined).contains(steps.main) ? .paperMap(map) : nil }

    init(_ map: Int, prompt: StoryPrompt, flag: Int) {
        self.map = map
        self.flag = flag
        reader = PromptReader(prompt)
    }

    mutating func tick(raw: Int, keys: [PromptReader.Key], screen: BlackScreen) {
        effects = []
        sound = nil
        switch steps.main {
        case 0:
            steps.increment()
            fallthrough
        case 1: cover(screen)
        case 2:
            effects.append(.fade(.reveals))
            steps.increment()
        case 3:
            let press = reader.tick(raw: raw, keys: keys)
            sound = press.sound
            if let answer = press.answer { steps.set(.main, to: answer == .yes ? Step.taken : Step.declined) }
        case Step.taken:
            effects.append(.take)
            steps.increment()
            fallthrough
        case Step.declined: cover(screen)
        default: effects += [.fade(.reveals), .leave]
        }
    }

    /// Event_ScreenFadeCmd with ScreenFadeCmd_Auto.
    private mutating func cover(_ screen: BlackScreen) {
        if steps.command == 0 {
            effects.append(.fade(.covers))
            steps.increment(.command)
        } else if screen.isBlack {
            steps.increment()
        }
    }
}
