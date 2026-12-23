/// Untimed map messages: SysState_ReadMessage_Update, or func_800DB870 when Harry stops first.
///
/// Every page waits for the action button. The original types a page out and lets the
/// first press complete it. SHR shows the whole page at once.
struct MessageScene: Sendable {
    private enum Phase: Sendable {
        case stopping
        /// Gfx_MapMsg_Draw spends one call on the setup of each page.
        case opening(page: Int)
        case reading(page: Int)
        /// The callback returns to gameplay on the tick after its message.
        case leaving
    }

    /// Event_WaitPlayerStop gives up after one second.
    private static let stopLimit = 4096

    private let pages: [String]
    private let isCallback: Bool
    private var phase: Phase
    private var steps = EventSteps()

    var subtitle: String? {
        guard case let .reading(page) = phase else { return nil }
        return pages[page]
    }

    /// - Parameter stopsFirst: Whether the text waits until Harry has come to a halt.
    init(_ pages: [String], stopsFirst: Bool = false) {
        precondition(!pages.isEmpty)
        self.pages = pages
        isCallback = stopsFirst
        phase = stopsFirst ? .stopping : .opening(page: 0)
    }

    /// Returns true when Harry can move again.
    mutating func tick(raw: Int, confirm: Bool, player: inout TownPlayer, collision: TownCollision) -> Bool {
        let hasStopped = player.speed == 0
        player.update(Float(raw) / 4096, controls: [], running: false, collision: collision)

        switch phase {
        case .stopping:
            if hasStopped { steps.increment() } else { steps.wait(Self.stopLimit, raw: raw) }
            if steps.main > 0 { phase = .opening(page: 0) }
        case .opening(let page):
            phase = .reading(page: page)
        case .reading(let page):
            guard confirm else { return false }

            if page + 1 < pages.count {
                phase = .opening(page: page + 1)
            } else if isCallback {
                phase = .leaving
            } else {
                return true
            }
        case .leaving:
            return true
        }

        return false
    }
}
