import SH1Assets

/// Event_DisplayMapMsgWithSfx: a sound at its place, and a moment later what Harry has to say about it.
struct RemarkScene: Sendable {
    /// Q12(0.2)
    private static let pause = 819

    let sound: StorySounds.Cue
    let place: SIMD3<Float>
    private var steps = EventSteps()
    private var reader: MessageReader
    /// Whether the last tick started the sound.
    private(set) var isSounding = false

    var page: StoryPage? { steps.main == 2 ? reader.page : nil }
    var rollout: TextRollout? { steps.main == 2 ? reader.rollout : nil }

    /// - Parameter pages: At least one.
    init(_ pages: [StoryPage], sound: StorySounds.Cue, at place: SIMD3<Float>) {
        self.sound = sound
        self.place = place
        reader = MessageReader(pages)
    }

    /// Returns true when Harry can move again.
    mutating func tick(raw: Int, confirm: Bool) -> Bool {
        isSounding = steps.main == 0
        switch steps.main {
        case 0:
            steps.increment()
            fallthrough
        case 1: steps.wait(Self.pause, raw: raw)
        case 2:
            if reader.tick(raw: raw, confirm: confirm) { steps.increment() }
        default: return true
        }
        return false
    }
}
