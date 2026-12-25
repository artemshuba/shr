import SH1Assets

/// Event_ItemTake: a thing turns in front of the camera while the game asks whether Harry takes it.
struct ItemTakeScene: Sendable {
    enum Outcome: Sendable { case taken, left }

    private enum Phase: Sendable { case loading, asking, leaving(Outcome) }

    /// How many of it there are. A gun has as many rounds in it.
    let count: Int
    /// The event flag that hides the thing in the room.
    let flag: Int
    private var phase = Phase.loading
    private(set) var reader: PromptReader
    private var turn: ItemTurn
    /// The model of this picture. Nil until it is there.
    private(set) var closeUp: ItemCloseUp?

    var item: StoryItem { turn.item }
    /// Whether the question is on the screen.
    var isAsking: Bool {
        if case .asking = phase { return turn.isThere }
        return false
    }

    /// Whether the thing is gone from the room. It comes back when he leaves it.
    var hidesThing: Bool {
        switch phase {
        case .loading: false
        case .asking: true
        case .leaving(let outcome): outcome == .taken
        }
    }

    init(_ item: StoryItem, count: Int = 1, prompt: StoryPrompt, flag: Int) {
        turn = ItemTurn(item)
        self.count = count
        self.flag = flag
        reader = PromptReader(prompt)
    }

    /// - Returns: The outcome once Harry can move again, whether the flag changes, and the sound of a press.
    mutating func tick(raw: Int, keys: [PromptReader.Key]) -> (outcome: Outcome?, sound: StorySounds.Cue?) {
        switch phase {
        case .loading:
            phase = .asking
            return (nil, nil)
        case .asking:
            turn.advance(raw: raw)
            closeUp = turn.closeUp
            guard turn.isThere else { return (nil, nil) }

            let press = reader.tick(raw: raw, keys: keys)
            if let answer = press.answer {
                phase = .leaving(answer == .yes ? .taken : .left)
                closeUp = nil
            }
            return (nil, press.sound)
        case .leaving(let outcome):
            return (outcome, nil)
        }
    }
}
