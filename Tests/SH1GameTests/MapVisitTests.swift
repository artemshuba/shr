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
    private static let patience = 1200
    /// No map knows this event flag.
    private static let spareFlag = 1600

    static let maps = Location.all.filter { !$0.hasOwnStory }

    /// A world in which nothing but one row can happen, and that at once.
    private func world(_ map: MapScene, with event: MapEvent) throws -> World {
        var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
        let row = MapEvent(
            row: event.row, requiredFlag: Self.spareFlag, completeFlag: event.completeFlag,
            transitionFlags: event.transitionFlags, target: event.target, trigger: .tick, activation: .automatic,
            sound: event.sound, song: event.song)
        world.play([row], flags: [Self.spareFlag])
        return world
    }

    /// Every row that the tables call playable starts, shows something and ends with a few presses.
    @Test(arguments: maps) func everyRowPlays(_ location: Location) throws {
        let map = try TestDisc.map(location), story = try #require(map.story)
        for event in story.playableRows where event.target != .setFlag {
            // A flag that stands for a taken thing would keep the row from starting.
            guard event.completeFlag != 0 || event.target.leavesPlace else { continue }

            var world = try world(map, with: event), hasStarted = false, hasEnded = false
            for step in 0..<Self.patience where !hasEnded {
                world.advance(seconds: 1.0 / 30, controls: [], running: false)
                hasEnded = world.nextLocation != nil || hasStarted && world.script == nil
                hasStarted = hasStarted || world.script != nil
                // Some rows can be read again, and would start over at once.
                if hasStarted { world.events.clearFlag(Self.spareFlag) }
                guard step.isMultiple(of: 4) else { continue }

                // The first answers of a choice can lead back to it, and the last one leaves.
                if world.question?.prompt.answers == nil { world.interact() } else { world.decline() }
            }
            #expect(hasStarted, "\(location.title) row \(event.row) \(event.target)")
            #expect(hasEnded, "\(location.title) row \(event.row) \(event.target) does not end")
        }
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
