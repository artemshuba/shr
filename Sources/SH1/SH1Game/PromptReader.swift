import SH1Assets

/// Gfx_MapMsg_Draw for a question. The answers show once all of the text does.
struct PromptReader: Sendable {
    enum Key: Sendable {
        case up, down, accept, decline
        /// Only shows the rest of the text.
        case skip
    }
    /// The place of an answer among those of a question.
    struct Answer: RawRepresentable, Hashable, Sendable {
        static let yes = Answer(rawValue: 0), no = Answer(rawValue: 1)

        let rawValue: Int
    }

    /// Q12 seconds that the chosen answer takes to go from red to white and back.
    private static let flashPeriod = 2048, flashShare = 1024
    private static let flashColors: [TextColor] = [.red, .white]

    let prompt: StoryPrompt
    /// Nil while the original spends one call on the setup.
    private(set) var rollout: TextRollout?
    private(set) var selection = Answer.yes
    private var flash = 0

    /// What the chosen answer looks like now. Nil until the answers show.
    var choiceColor: TextColor? {
        guard rollout?.isComplete == true else { return nil }

        return Self.flashColors[flash / Self.flashShare]
    }

    /// g_MapMsg_SelectCancelIdx: the answer of a player who wants none.
    private var refusal: Answer { Answer(rawValue: prompt.count - 1) }

    init(_ prompt: StoryPrompt) { self.prompt = prompt }

    /// - Returns: The answer once there is one, and the sound of a press.
    mutating func tick(raw: Int, keys: [Key]) -> (answer: Answer?, sound: StorySounds.Cue?) {
        guard var typing = rollout else {
            rollout = TextRollout(prompt.text)
            return (nil, nil)
        }
        guard typing.isComplete else {
            typing.advance(raw: raw)
            if keys.contains(where: { $0 != .up && $0 != .down }) { typing.complete() }
            rollout = typing
            return (nil, nil)
        }

        flash = (flash + raw) % Self.flashPeriod
        for key in keys {
            switch key {
            case .up where selection.rawValue > 0: return select(selection.rawValue - 1)
            case .down where selection != refusal: return select(selection.rawValue + 1)
            case .up, .down, .skip: break
            case .accept: return (selection, selection == refusal ? .declines : .accepts)
            case .decline: return (refusal, .declines)
            }
        }
        return (nil, nil)
    }

    private mutating func select(_ place: Int) -> (answer: Answer?, sound: StorySounds.Cue?) {
        selection = Answer(rawValue: place)
        flash = 0
        return (nil, .choice)
    }
}
