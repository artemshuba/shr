import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// MAP2_S02 between the police station and the hospital, with places and times from the running original.
@Suite(.needsDisc)
struct CentralTownTests {
    private static let rate = 50.0

    /// Row 5 and Map_WorldObjectsUpdate. The picture comes back faster and faster while Harry falls.
    @Test func pictureClearsAsHarryFallsIntoTheOtherWorld() throws {
        var world = try Self.world(at: [-115.5, -111], facing: .pi, flags: [352])
        play(&world, for: 2) { $0.events.flags.contains(191) && $0.script == nil }
        #expect(world.encounter?.scene.isFlashlightOn == false && world.whiteOpacity > 0.6)

        play(&world, for: 1, [.forward]) { $0.encounter?.scene.injury.falls != nil }
        #expect(world.whiteOpacity > 0.55)
        // At the first pace of 0.25 a second this would take more than two seconds.
        play(&world, for: 1.2, [.forward]) { $0.screen.isClear }
        #expect(world.screen.isClear && world.player.position.y == -2)
    }

    /// Two steps behind the gate of the hospital, 0.3 s apart.
    @Test func somebodyWalksBehindTheGate() throws {
        var world = try Self.world(at: [-96.2, 82], facing: .pi), times = [Int]()
        for tick in 0..<Int(3 * Self.rate) {
            world.advance(seconds: 1 / Self.rate, controls: [.forward], running: false)
            let steps = world.sceneSounds.filter { $0.cue.rawValue == 1492 && $0.order == .plays }
            if !steps.isEmpty { times.append(tick) }
        }
        #expect(times.count == 2 && (14...17).contains((times.last ?? 0) - (times.first ?? 0)))
        #expect(world.events.flags.contains(192))
    }

    private static func world(
        at place: SIMD2<Float>, facing yaw: Float, flags: Set<Int> = []
    ) throws -> World {
        var condition = StoryCondition(), belongings = Belongings()
        condition.isFlashlightOn = true
        belongings.take(.flashlight, count: 1)
        let map = try TestDisc.map(.centralTown)
        var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
        world.restart(
            from: StorySave(flags: [], position: place, yaw: yaw, belongings: belongings, condition: condition))
        for _ in 0..<100 { world.advance(seconds: 1 / rate, controls: [], running: false) }
        world.player.place(at: place, facing: yaw, collision: world.collision)
        world.play(map.events, flags: flags)
        return world
    }

    private func play(
        _ world: inout World, for seconds: Double, _ controls: Set<Control> = [], until isDone: (World) -> Bool
    ) {
        for _ in 0..<Int(seconds * Self.rate) where !isDone(world) {
            world.advance(seconds: 1 / Self.rate, controls: controls, running: false)
        }
    }
}
