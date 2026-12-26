/// SysState_GameOver_Update: the words, then a hint, and the main menu comes back.
///
/// The steps keep the numbers of the original.
struct GameOverScene: Sendable {
    enum Effect: Equatable, Sendable {
        case fade(BlackScreen.Fade, speed: Double)
        /// Game_WarmBoot
        case ends
    }

    /// Q12 seconds.
    private static let wordsTime = 4 * 4096, tipTime = 8 * 4096
    private static let slowFade = 0.5, quickFade = 2.0
    private static let tipCount = 15
    /// The hints for a map where the flashlight works. They come up more often there, and the others elsewhere.
    private static let flashlightTips = 13...14
    private static let likelyWeight = 3

    /// Nil on Hard, where the words are all there is.
    private let tip: Int?
    private var steps = EventSteps()
    private var elapsed = 0
    /// Nil while the last picture of the game fades out.
    private(set) var picture: GameOverPicture?
    /// SD_Call(19): the last sounds of the map end with the words.
    var hasSilenced: Bool { steps.main > 4 }
    /// What the last tick asked for.
    private(set) var effects = [Effect]()

    /// - Parameters:
    ///   - seen: The hints that have been shown. All of them come up again once none is left.
    ///   - usesFlashlight: Whether the map lets Harry use the flashlight, or is dark.
    ///   - showsTip: Whether a hint follows the words.
    init(seen: inout Set<Int>, usesFlashlight: Bool, showsTip: Bool, random: inout CombatRandom) {
        guard showsTip else {
            tip = nil
            return
        }

        if seen.count == Self.tipCount { seen = [] }

        let left = (0..<Self.tipCount).filter { !seen.contains($0) }
        let weights = left.map { Self.flashlightTips.contains($0) == usesFlashlight ? Self.likelyWeight : 1 }
        var draw = random.rand16() % weights.reduce(0, +)
        var choice = 0
        while draw >= weights[choice] {
            draw -= weights[choice]
            choice += 1
        }
        tip = left[choice]
        seen.insert(left[choice])
    }

    mutating func tick(raw: Int, isPressed: Bool, screen: BlackScreen) {
        effects = []
        switch steps.main {
        case 0:
            steps.increment()
            fallthrough
        case 1: fade(.covers, speed: Self.slowFade, screen)
        case 2:
            effects.append(.fade(.reveals, speed: Self.slowFade))
            steps.increment()
            fallthrough
        case 3:
            picture = .words
            wait(Self.wordsTime, raw: raw, isPressed: isPressed)
        case 4: fade(.covers, speed: Self.quickFade, screen)
        case 5:
            guard tip != nil else {
                effects.append(.ends)
                return
            }

            steps.increment()
            fallthrough
        case 6:
            picture = tip.map { .tip($0) }
            fade(.reveals, speed: Self.quickFade, screen)
            elapsed = 0
        case 7: wait(Self.tipTime, raw: raw, isPressed: isPressed)
        case 8: fade(.covers, speed: Self.quickFade, screen)
        default: effects.append(.ends)
        }
    }

    private mutating func wait(_ limit: Int, raw: Int, isPressed: Bool) {
        elapsed += raw
        if isPressed || elapsed > limit { steps.increment() }
    }

    /// Event_ScreenFadeCmd with ScreenFadeCmd_Auto.
    private mutating func fade(_ fade: BlackScreen.Fade, speed: Double, _ screen: BlackScreen) {
        if steps.command == 0 {
            effects.append(.fade(fade, speed: speed))
            steps.increment(.command)
        } else if fade == .covers ? screen.isBlack : screen.isClear {
            steps.increment()
        }
    }
}
