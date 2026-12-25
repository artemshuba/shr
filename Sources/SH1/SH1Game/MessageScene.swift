import SH1Assets

/// Untimed map messages: SysState_ReadMessage_Update, or func_800DB870 when Harry stops first.
struct MessageScene: Sendable {
    private enum Phase: Sendable {
        case stopping, reading
        /// The callback returns to gameplay on the tick after its message.
        case leaving
    }

    /// Event_WaitPlayerStop gives up after one second.
    static let stopLimit = 4096

    private let isCallback: Bool
    private var phase: Phase
    private var reader: MessageReader
    private var steps = EventSteps()

    var page: StoryPage? { phase == .reading ? reader.page : nil }
    var subtitle: String? { page?.text }
    var rollout: TextRollout? { phase == .reading ? reader.rollout : nil }

    /// - Parameter stopsFirst: Whether the text waits until Harry has come to a halt.
    init(_ pages: [StoryPage], stopsFirst: Bool = false) {
        reader = MessageReader(pages)
        isCallback = stopsFirst
        phase = stopsFirst ? .stopping : .reading
    }

    /// Returns true when Harry can move again.
    ///
    /// - Parameter isFrozen: Whether the world stands still, so that only the text goes on.
    mutating func tick(
        raw: Int, confirm: Bool, isFrozen: Bool = false, player: inout TownPlayer, collision: TownCollision
    ) -> Bool {
        let hasStopped = player.speed == 0
        if !isFrozen { player.update(Float(raw) / 4096, controls: [], running: false, collision: collision) }

        switch phase {
        case .stopping:
            if hasStopped { steps.increment() } else { steps.wait(Self.stopLimit, raw: raw) }
            if steps.main > 0 { phase = .reading }
            return false
        case .reading:
            guard reader.tick(raw: raw, confirm: confirm) else { return false }

            phase = .leaving
            return !isCallback
        case .leaving:
            return true
        }
    }
}
