import SH1TestSupport
@testable import SH1Assets
import SHCore
@testable import SH1Game

/// Opens one row of a map and gives it the buttons of a player, one picture of the original after another.
struct RiddlePlayer {
    /// No map knows this event flag.
    private static let spareFlag = 1600
    /// The pictures of the original in a second.
    private static let pictureRate = 25.0
    /// How near the cursor has to come, in pixels.
    private static let reach = 2
    /// More pictures than any scene needs between two answers.
    private static let patience = 1500

    var world: World
    /// The flags before the first button.
    private let flags: Set<Int>

    /// Whether Harry is free again.
    var isOver: Bool { world.script == nil || world.nextLocation != nil }
    /// The flags that the scene has set, and those that it has cleared.
    var changes: (set: Set<Int>, cleared: Set<Int>) {
        let now = world.events.flags
        return (now.subtracting(flags), flags.subtracting(now))
    }

    /// - Parameters:
    ///   - number: The row of a table of events.
    ///   - item: What Harry uses on it.
    init(_ location: Location, row number: Int, flags: Set<Int> = [], using item: Int? = nil) throws {
        let map = try TestDisc.map(location)
        guard let event = map.story?.events.first(where: { $0.row == number }) else {
            throw FormatError("\(location.title) has no row \(number).")
        }

        world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
        self.flags = world.events.flags.union(flags).subtracting([event.completeFlag])
        let row = MapEvent(
            row: number, requiredFlag: Self.spareFlag, completeFlag: event.completeFlag,
            transitionFlags: event.transitionFlags, target: event.target, trigger: .tick, activation: .automatic,
            sound: event.sound, song: event.song)
        world.play([row], flags: self.flags.union([Self.spareFlag]))
        wait { $0.world.script != nil }
        world.events.clearFlag(Self.spareFlag)
        if let item { world.visit?.program.begin(row: number, usedItem: item) }
    }

    mutating func advance() { world.advance(seconds: 1 / Self.pictureRate, controls: [], running: false) }

    /// Nothing is pressed until the condition holds or the scene is over.
    mutating func wait(until isReached: (Self) -> Bool = { $0.isOver }) {
        for _ in 0..<Self.patience where !isReached(self) { advance() }
    }

    /// Turns the pages before the question, if there are any, and chooses.
    ///
    /// - Parameter place: Nil for the button that cancels.
    mutating func answer(_ place: Int?) {
        while !isOver && world.question?.rollout?.isComplete != true {
            world.interact()
            advance()
        }
        guard let place else {
            world.decline()
            advance()
            return
        }

        for _ in 0..<place {
            world.advance(seconds: 1 / Self.pictureRate, controls: [.backward], running: false)
            advance()
        }
        world.interact()
        advance()
    }

    /// - Parameter goal: What ``World/cursor`` shows there.
    mutating func press(at goal: SIMD2<Int>) {
        turnPages()
        for _ in 0..<Self.patience {
            guard let cursor = world.cursor else {
                advance()
                continue
            }

            let gap = goal &- cursor
            var way = Set<Control>()
            if abs(gap.x) > Self.reach { way.insert(gap.x > 0 ? .right : .left) }
            if abs(gap.y) > Self.reach { way.insert(gap.y > 0 ? .backward : .forward) }
            guard !way.isEmpty else { break }

            world.advance(seconds: 1 / Self.pictureRate, controls: way, running: false)
        }
        world.interact()
        advance()
    }

    /// Reads on until there is a cursor, or the scene is over.
    private mutating func turnPages() {
        for _ in 0..<Self.patience where !isOver && world.cursor == nil {
            if world.page != nil { world.interact() }
            advance()
        }
    }

    /// Leaves the riddle. The original does not hear the button while it still shows what the last one has done.
    mutating func leave() {
        let pause = 20
        for _ in 0..<pause { advance() }
        turnPages()
        world.decline()
        wait()
    }

    /// The button that skips stays down for some pictures.
    mutating func holdSkip(pictures: Int) {
        world.skipKey(down: true)
        for _ in 0..<pictures { advance() }
        world.skipKey(down: false)
    }

    mutating func decline() {
        world.decline()
        advance()
    }
}
