import SH1Assets

/// Event_ItemTake: a thing turns in front of the camera while the game asks whether Harry takes it.
struct ItemTakeScene: Sendable {
    enum Outcome: Sendable { case taken, left }

    private enum Phase: Sendable { case loading, asking, leaving(Outcome) }

    /// Q12. The model reaches its size in a quarter of a second.
    private static let fullScale = 4096, halfScale = 2048

    let item: StoryItem
    /// How many of it there are. A gun has as many rounds in it.
    let count: Int
    /// The event flag that hides the thing in the room.
    let flag: Int
    private var phase = Phase.loading
    private(set) var reader: PromptReader
    private var growth = 0
    /// `g_Items_PickupAnimState`: the model grows, stands and then turns.
    private var stage = 0
    private var angle = 0
    /// The model of this picture. Nil until it is there.
    private(set) var closeUp: ItemCloseUp?

    /// Whether the question is on the screen.
    var isAsking: Bool {
        if case .asking = phase { return stage > 0 }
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
        self.item = item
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
            animate(raw: raw)
            guard stage > 0 else { return (nil, nil) }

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

    /// Gfx_PickupItemAnimate.
    private mutating func animate(raw: Int) {
        var scale = Self.fullScale
        switch stage {
        case 0:
            if growth >= Self.halfScale { stage = 1 }
            scale = growth * 2
            angle = 0
        case 1: stage = 2
        default: break
        }

        closeUp = ItemCloseUp(item: item, scale: Float(scale) / 4096, angle: Float(angle) * .pi / 2048)
        growth = min(Self.halfScale, growth + raw * 2)
        angle += raw >> 1
    }
}
