import SH1Assets
import simd

/// EUR game.h, SysWork_StateStepSet / Increment / Reset. Only explicit
/// fallthrough in the caller can execute another case on this tick.
struct EventSteps: Sendable, Equatable {
    enum Level { case main, substep, command }

    private(set) var main = 0
    private(set) var substep = 0
    private(set) var command = 0
    var mainData = 0
    var substepData = 0

    mutating func set(_ level: Level, to value: Int) {
        switch level {
        case .main:
            main = value
            mainData = 0
            set(.substep, to: 0)
        case .substep:
            substep = value
            substepData = 0
            command = 0
        case .command:
            command = value
        }
    }

    mutating func increment(_ level: Level = .main) {
        switch level {
        case .main: set(.main, to: main + 1)
        case .substep: set(.substep, to: substep + 1)
        case .command: command += 1
        }
    }

    mutating func reset() { set(.main, to: -1) }

    /// Event_WaitTimer accumulates raw Q12 seconds even if motion is paused.
    mutating func wait(_ delay: Int, raw: Int, incrementSubstep: Bool = false) {
        substepData += raw
        if substepData > delay { increment(incrementSubstep ? .substep : .main) }
    }
}

/// One second is 4096 units. Distribute the remainder across simulation
/// ticks instead of rounding every 120 Hz step to the same integer.
struct EventClock: Sendable {
    private var remainder = 0
    let hz: Int

    init(hz: Int) { self.hz = hz }

    mutating func tick() -> Int {
        remainder += 4096
        let elapsed = remainder / hz
        remainder %= hz
        return elapsed
    }
}

/// The system state owns the selected row even before the first callback tick.
/// Matches Event_Update, GameState_InGame_Update and SysState_EventCallback_Update.
struct EventDispatcher: Sendable {
    enum State: Sendable {
        case gameplay
        case selected(MapEvent)
        case running(MapEvent)
        case unavailable(MapEvent)
    }

    private(set) var state = State.gameplay
    private(set) var flags = Set<Int>()
    private var entries: [MapEvent]
    private var actionPending = false
    private var previousRow: Int?

    // Event_Update consumes a flag-only row in place. An exclusive match
    // stays latched until the player leaves or another row wins the scan.
    private mutating func scan(at point: SIMD2<Float>, yaw: Float, action: Bool, worldLit: Bool = true) {
        guard let row = next(at: point, yaw: yaw, action: action, worldLit: worldLit) else {
            previousRow = nil
            return
        }
        if row.activation == .exclusive && previousRow == row.row { return }
        if row.target == .setFlag {
            setFlag(row.completeFlag)
            previousRow = nil
            return
        }
        previousRow = row.row
        state = .selected(row)
    }

    /// Metres that Event_CollideFacingCheck reaches, from a point behind Harry, and how far to the side.
    private static let reach: Float = 0.8, back: Float = 0.125, reachAngle: Float = .pi / 6

    /// Whether Harry looks at a thing within his reach.
    private static func reaches(_ center: SIMD2<Float>, from position: SIMD2<Float>, yaw: Float) -> Bool {
        let way = center - (position - SIMD2.forward(yaw) * back)
        guard simd_length(way) <= reach else { return false }

        return abs((way.yaw - yaw).wrapped) <= reachAngle
    }

    /// Event_CollideObbFacingCheck: whether half a metre straight ahead crosses the front of a line.
    ///
    /// In the units of the original, Q12 on its axes, because a point right on an edge counts.
    private static func crosses(
        _ center: SIMD2<Float>, heading: Int, halfWidth: Int, from position: SIMD2<Float>, yaw: Float
    ) -> Bool {
        let turn = GroanerMovement.units(yaw), angle = heading << 4
        let ahead = SIMD2(CombatAngles.sine(turn) >> 1, CombatAngles.sine(turn + 1024) >> 1)
        let half = SIMD2(
            (-CombatAngles.sine(angle + 1024) * halfWidth) >> 4, (CombatAngles.sine(angle) * halfWidth) >> 4)
        let gap = SIMD2(
            GroanerMovement.q(center.x) - GroanerMovement.q(position.x),
            GroanerMovement.q(position.y) - GroanerMovement.q(center.y))
        let first = gap &- half, second = gap &+ half
        for axis in 0..<2 {
            guard max(ahead[axis], 0) >= min(first[axis], second[axis]),
                min(ahead[axis], 0) <= max(first[axis], second[axis])
            else { return false }
        }

        let along = second &- first
        return first.x * ahead.y - ahead.x * first.y <= 0 && second.x * ahead.y - ahead.x * second.y >= 0
            && along.x * first.y - first.x * along.y >= 0
            && (ahead.x - first.x) * along.y - along.x * (ahead.y - first.y) < 1
    }

    init(_ entries: [MapEvent], flags: Set<Int> = []) {
        self.entries = entries
        self.flags = flags
    }

    var current: MapEvent? {
        switch state {
        case let .selected(row), let .running(row): row
        case .gameplay, .unavailable: nil
        }
    }

    mutating func requestAction() {
        if case .gameplay = state { actionPending = true }
    }

    mutating func cancelAction() { actionPending = false }

    mutating func setFlag(_ id: Int) {
        if id != 0 { flags.insert(id) }
    }

    mutating func clearFlag(_ id: Int) { flags.remove(id) }

    /// The music of a map keeps its own notes among the flags.
    mutating func replaceFlags(with flags: Set<Int>) { self.flags = flags }

    /// Selection never executes its target in the same tick. The current player
    /// has no combat or incapacitated states.
    ///
    /// - Parameter worldLit: WorldEnv_IsWorldLit. Without light the button finds little more than doors.
    mutating func beginTick(
        at position: SIMD2<Float>, yaw: Float,
        playerBusy: Bool = false, worldLit: Bool = true
    ) -> MapEvent? {
        defer { actionPending = false }
        switch state {
        case .gameplay:
            scan(at: position, yaw: yaw, action: actionPending && !playerBusy, worldLit: worldLit)
            return nil
        case let .selected(row), let .running(row):
            switch row.target {
            case .room, .map: setFlag(row.completeFlag)
            case .callback, .cafe, .function:
                if row.transitionFlags != 0 { setFlag(row.completeFlag) }
            default: break
            }
            state = .running(row)
            return row
        case .unavailable:
            return nil
        }
    }

    /// A callback with zero transition bits owns its own flag writes. A movie
    /// sets its flag only after playback finishes or an accepted movie skip.
    mutating func returnToGameplay(at position: SIMD2<Float>, yaw: Float) {
        guard case let .running(row) = state else { return }
        switch row.target {
        case .movie, .message: setFlag(row.completeFlag)
        default: break
        }
        state = .gameplay
        // Event_Update(true) uses the final actor pose and disables buttons.
        scan(at: position, yaw: yaw, action: false)
    }

    /// A loaded room starts with an ordinary gameplay tick, without the rescan above.
    mutating func enterRoom() {
        guard case .running = state else { return }
        state = .gameplay
        previousRow = nil
    }

    /// The rows around Harry that wait for a thing, by the thing: `g_ItemTriggerItemIds` and `g_ItemEvents`.
    func wantedItems(at position: SIMD2<Float>, yaw: Float, worldLit: Bool) -> [StoryItem: MapEvent] {
        var wanted = [StoryItem: MapEvent]()
        for row in entries where isActive(row, at: position, yaw: yaw, action: false, worldLit: worldLit) {
            // Event_Update looks no further than the first row that it can run.
            guard row.activation == .item, let item = row.requiredItem.map(StoryItem.init(rawValue:)) else { break }

            wanted[item] = wanted[item] ?? row
        }
        return wanted
    }

    /// The row that waits for the thing that Harry has used: `lastUsedItem`.
    mutating func select(_ row: MapEvent) {
        guard case .gameplay = state else { return }

        actionPending = false
        previousRow = row.row
        state = .selected(row)
    }

    /// Keep the first unsupported row available for inspection while allowing
    /// exploration. Never acknowledge playback or scan past this boundary.
    mutating func suspendSelection() {
        if case let .selected(row) = state { state = .unavailable(row) }
    }

    /// Takes the row that is selected out of the map, so that all others go on.
    mutating func leaveOut() {
        guard case let .selected(row) = state else { return }

        entries.removeAll { $0.row == row.row }
        state = .gameplay
        previousRow = nil
    }

    func next(at position: SIMD2<Float>, yaw: Float, action: Bool, worldLit: Bool = true) -> MapEvent? {
        entries.first {
            $0.activation != .item && isActive($0, at: position, yaw: yaw, action: action, worldLit: worldLit)
        }
    }

    private func isActive(
        _ event: MapEvent, at position: SIMD2<Float>, yaw: Float, action: Bool, worldLit: Bool
    ) -> Bool {
        // Row flag 0 means none, although the save of a demo has that bit set.
        guard !(event.completeFlag != 0 && event.endsWithFlag && flags.contains(event.completeFlag)),
            event.requiredFlag == 0 || flags.contains(event.requiredFlag)
        else { return false }

        switch event.trigger {
        case .tick: return true
        case _ where event.activation == .button && !(action && (worldLit || event.worksInDark)): return false
        case let .box(center, radii):
            let delta = position - center
            return abs(delta.x) <= radii.x && abs(delta.y) <= radii.y
        case let .near(center): return Self.reaches(center, from: position, yaw: yaw)
        case let .strip(center, heading, halfWidth):
            // Event_CollideObbCheck uses *unsigned* depth in [0,4 m].
            // Transform renderer Z back to the original axis before rotation.
            let dx = Int(((position.x - center.x) * 4096).rounded())
            let dz = Int(((center.y - position.y) * 4096).rounded())
            let width = halfWidth << 8
            guard abs(dx) <= width * 2, abs(dz) <= width * 2 else { return false }
            let angle = -Double(heading) * .pi / 128
            let s = Int((sin(angle) * 4096).rounded()), c = Int((cos(angle) * 4096).rounded())
            let depth = (-dx * s + dz * c) >> 12
            return (0...16384).contains(depth) && abs((dx * c + dz * s) >> 12) <= width
        case let .facing(center, heading, halfWidth):
            return Self.crosses(center, heading: heading, halfWidth: halfWidth, from: position, yaw: yaw)
        }
    }
}

/// Timed PAL J0 and J1 pages. Gfx_MapMsg_Draw spends one call on setup.
/// Drawing the page installs its timer after the countdown phase. Reaching
/// another page yields until the next call, without carrying excess time.
struct Dialogue: Sendable {
    enum Step: Equatable, Sendable {
        case goesOn
        /// MapMsgState_Finish. ``page`` is another one, and its voice can begin.
        case turns
        case ends
    }

    /// The page of the group's messages that is on or comes next.
    private(set) var page: Int
    private var remaining: Int?
    private(set) var text: String?
    private(set) var rollout: TextRollout?
    /// Whether a press turns the page that is on, and whether one has.
    private var isSkippable = false, isTurned = false
    /// `isMsgStringSet`
    private var isOpen = false
    /// `loadAudio`: whether the voice of the page has not got to the drive yet.
    private var awaitsVoice = false

    init(id: Int) { page = id - 16 }

    init(page: Int) { self.page = page }

    /// - Parameter voice: What the voices do, if the page has one: BgmStatusFlag_VoiceDialog. It shows once the disc
    ///   is there, and until then no press counts.
    mutating func poll(raw: Int, messages: [StoryMessage], voice: VoiceStream.State? = nil) -> Step {
        guard isOpen else {
            isOpen = true
            awaitsVoice = true
            return .turns
        }
        if voice == .isPending { awaitsVoice = false }
        guard voice == nil || voice != .isPending && !awaitsVoice else { return .goesOn }

        let message = messages[page]
        if let remaining {
            // A page that is still being typed cannot end.
            let isTyped = rollout?.isComplete == true
            rollout?.advance(raw: raw)
            self.remaining = max(0, remaining - raw)
            guard isTurned || remaining <= raw && isTyped else { return .goesOn }
            isTurned = false
            text = nil
            rollout = nil
            self.remaining = nil
            if message.endsGroup || page + 1 == messages.count { return .ends }

            page += 1
            awaitsVoice = true
            return .turns
        } else {
            text = message.text
            isSkippable = message.isSkippable
            rollout = TextRollout(message.text)
            if message.isInstant { rollout?.complete() }
            remaining = Int(message.duration * 4096)
        }
        return .goesOn
    }

    /// A press shows the whole page. Another one turns it, but only if the page lets it.
    mutating func complete() {
        if isSkippable && rollout?.isComplete == true { isTurned = true } else { rollout?.complete() }
    }
}
