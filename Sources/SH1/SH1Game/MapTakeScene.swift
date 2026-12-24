import SH1Assets

/// MapEvent_MapItemTake of MAP0_S01: the paper map covers the picture while the game asks whether Harry takes it.
///
/// The steps keep the numbers of the original.
struct MapTakeScene: Sendable {
    enum Effect: Equatable, Sendable {
        case fade(BlackScreen.Fade)
        /// The Air Screamer waits outside, and the camera looks at the window.
        case showWindow
        case leave
    }

    private enum Step { static let declined = 4, accepted = 6, waits = 11 }

    private var steps = EventSteps()
    private(set) var reader: PromptReader
    /// What the last tick asked for.
    private(set) var effects = [Effect]()
    private(set) var sound: StorySounds.Cue?
    /// Whether the paper map has the screen.
    private(set) var showsMap = false

    var isAsking: Bool { steps.main == 3 }

    init(_ prompt: StoryPrompt) { reader = PromptReader(prompt) }

    mutating func tick(raw: Int, keys: [PromptReader.Key], screen: BlackScreen) {
        effects = []
        sound = nil
        switch steps.main {
        case 0:
            steps.increment()
            fallthrough
        case 1: cover(screen)
        case 2:
            showsMap = true
            effects.append(.fade(.reveals))
            steps.increment()
            fallthrough
        case 3:
            let press = reader.tick(raw: raw, keys: keys)
            sound = press.sound
            if let answer = press.answer {
                steps.set(.main, to: answer == .yes ? Step.accepted : Step.declined)
            }
        case Step.declined: cover(screen)
        case Step.declined + 1:
            showsMap = false
            effects.append(.fade(.reveals))
            steps.reset()
        case Step.accepted:
            steps.increment()
            fallthrough
        case Step.accepted + 1: cover(screen)
        case Step.accepted + 2:
            showsMap = false
            effects += [.fade(.reveals), .showWindow]
            steps.set(.main, to: Step.waits)
        case Step.waits:
            if screen.isClear { steps.increment() }
        default: effects.append(.leave)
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
