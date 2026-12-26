import SH1TestSupport
@testable import SH1Assets
import SHCore
import simd
import Testing
@testable import SH1Game

/// The maps whose tables and functions tell their story.
@Suite(.needsDisc)
struct MapVisitTests {
    /// Pictures at 30 a second, more than any row needs that gets presses.
    private static let patience = 9000
    /// The pictures between two presses.
    private static let pressInterval = 4
    /// No map knows this event flag.
    private static let spareFlag = 1600

    /// What only the end of a fight sets.
    private static let fightFlags = Set(
        [StagedEnemy.floatstinger, .twinfeeler, .monsterCybil, .monsterIncubator, .incubus].flatMap {
            [$0.endFlag(isHalfway: true), $0.endFlag(isHalfway: false)]
        })

    static let maps = Location.all.filter { !$0.hasOwnStory }

    /// Every row that the tables call playable starts, shows something and ends with a few presses.
    @Test(arguments: maps) func everyRowPlays(_ location: Location) throws {
        let map = try TestDisc.map(location), story = try #require(map.story)
        for event in story.playableRows where event.target != .setFlag {
            // A flag that stands for a taken thing would keep the row from starting.
            guard event.completeFlag != 0 || event.target.leavesPlace else { continue }
            // The scene after a fight needs the boss: ``StoryBossTests``.
            guard !Self.fightFlags.contains(event.requiredFlag) else { continue }

            var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
            if let last = scene(before: event, in: story) { play(last, in: &world) }
            let (hasStarted, hasEnded) = play(event, in: &world), step = world.visit?.program.step ?? 0
            #expect(hasStarted, "\(location.title) row \(event.row) \(event.target)")
            #expect(hasEnded, "\(location.title) row \(event.row) \(event.target) does not end, step \(step)")
        }
    }

    /// The scene that this one goes on from, with the characters and Harry where that one has left them.
    private func scene(before event: MapEvent, in story: MapStory) -> MapEvent? {
        guard case .tick = event.trigger, event.requiredFlag != 0, event.slot != nil else { return nil }

        return story.playableRows.first { $0.completeFlag == event.requiredFlag && $0.slot != nil }
    }

    /// Nothing but this row can happen, and that at once.
    ///
    /// - Returns: Whether it has begun, and whether it is over.
    @discardableResult
    private func play(_ event: MapEvent, in world: inout World) -> (hasStarted: Bool, hasEnded: Bool) {
        let row = MapEvent(
            row: event.row, requiredFlag: Self.spareFlag, completeFlag: event.completeFlag,
            transitionFlags: event.transitionFlags, target: event.target, trigger: .tick, activation: .automatic,
            sound: event.sound, song: event.song)
        // The world around a scene goes on only where Harry is.
        if let place = event.trigger.center { world.player.place(at: place, facing: 0, collision: world.collision) }
        world.play([row], flags: world.events.flags.union([Self.spareFlag]))

        world.events.clearFlag(event.completeFlag)
        var hasStarted = false
        for step in 0..<Self.patience {
            world.advance(seconds: 1.0 / 30, controls: [], running: false)
            // A short one is over before anybody has seen it.
            let isDone = event.completeFlag != 0 && world.events.flags.contains(event.completeFlag)
            hasStarted = hasStarted || isDone && world.script == nil
            if world.nextLocation != nil || hasStarted && world.script == nil { return (hasStarted, true) }

            hasStarted = hasStarted || world.script != nil
            // Some rows can be read again, and would start over at once.
            if hasStarted { world.events.clearFlag(Self.spareFlag) }
            guard step.isMultiple(of: Self.pressInterval) else { continue }

            // The first answers of a choice can lead back to it, and the last one leaves. So do a riddle and a lock.
            let leaves =
                world.question?.prompt.answers != nil || world.cursor != nil || StoryLock(world.picture) != nil
            if leaves { world.decline() } else { world.interact() }
        }
        return (hasStarted, false)
    }

    /// Harry stands on the ground of every map, and the world goes on around him for a while.
    @Test(arguments: maps) func everyMapRuns(_ location: Location) throws {
        let map = try TestDisc.map(location)
        var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
        for _ in 0..<90 { world.advance(seconds: 1.0 / 30, controls: [.forward], running: false) }
        #expect(world.visit != nil && world.combat != nil)
        #expect(world.visiblePlayer?.position.x.isFinite == true)
    }
}

extension MapEvent.Target {
    fileprivate var leavesPlace: Bool {
        switch self {
        case .room, .map: true
        default: false
        }
    }
}

extension MapEvent.Trigger {
    /// Where Harry sets it off. Nil for a row that needs no place.
    fileprivate var center: SIMD2<Float>? {
        switch self {
        case .tick: nil
        case .box(let center, _), .strip(let center, _, _), .near(let center), .facing(let center, _, _): center
        }
    }
}
