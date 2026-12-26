import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// What the functions of the school draw themselves, compared with the original in pictures. When each effect shows
/// follows from the steps of the scenes in the decompilation.
@Suite(.needsDisc)
struct SchoolEffectsTests {
    private typealias Sheet = ParticleSheets.Sheet

    private static let picture = 1.0 / 25
    /// No flag of the game. It starts a scene by itself.
    private static let starter = 1600
    /// The medallion lies in the wall of the clock tower.
    private static let medallion = 72
    /// Harry has taken the rubber ball out of the drain, so water runs there.
    private static let drained = 113
    /// Harry has opened the lockers beside the one with the body.
    private static let openLockers = Set(100...104)
    /// Chara_LockerDeadBody
    private static let lockerBody = 25

    /// The fumes over the hand with the key.
    @Test func acidLeavesFumes() throws {
        var walker = try StoryWalker(Location(MapName(1, 1)), at: [-59.2, -98.9])
        let record = try play(slot: 6, in: &walker)
        #expect(record.sheets == [.fumes] && record.failures == 0)
    }

    /// The water that runs in the yard and falls into the drain.
    @Test func waterRunsIntoTheDrain() throws {
        var walker = try StoryWalker(Location(MapName(1, 2)), at: [-15, 48.6], flags: [Self.drained])
        #expect(sheets(in: &walker, pictures: 100) == [.stream])

        walker = try StoryWalker(Location(MapName(1, 2)), at: [-15, 48.6])
        #expect(sheets(in: &walker, pictures: 100).isEmpty)
    }

    /// The valve on the roof lets the water out, with splashes where it lands.
    @Test func valveLetsTheWaterOut() throws {
        var walker = try StoryWalker(Location(MapName(1, 3)), at: [-11.45, 12.95])
        let record = try play(slot: 8, in: &walker)
        #expect(record.sheets == [.stream, .drops] && record.failures == 0)
    }

    /// locker_dead_body.c: Harry opens the locker, and the body falls out.
    @Test func bodyFallsOutOfTheLocker() throws {
        let map = Location(MapName(1, 3)), story = try #require(try TestDisc.map(map).story)
        let row = try #require(story.events.first { $0.slot == 13 })
        var walker = try StoryWalker(map, at: [-57.9, -17.6], flags: Self.openLockers)
        let record = try play(row, in: &walker)
        #expect(record.characters.contains(Self.lockerBody) && record.failures == 0)
    }

    /// The lights in the sky.
    @Test func lightsComeDownFromTheSky() throws {
        var walker = try StoryWalker(Location(MapName(1, 3)), at: [-18, 10])
        let record = try play(slot: 16, in: &walker)
        #expect(record.sheets == [.lights] && record.failures == 0)
    }

    /// func_80064FC0 has the medallion shine in the wall.
    @Test func medallionGlows() throws {
        var walker = try StoryWalker(Location(MapName(1, 0)), at: [21.6, 15.9], flags: [Self.medallion])
        turn(&walker, to: .pi)
        #expect(sheets(in: &walker, pictures: 50) == [.glow])
        // One round picture that faces the camera, on the wall of the tower.
        let packet = try #require(walker.world.particles?.packets.first)
        #expect(packet.corners.count == 4 && Set(packet.corners.map(\.place)).count == 1)
        #expect(simd_reduce_max(packet.corners[0].light) > 0)

        walker = try StoryWalker(Location(MapName(1, 0)), at: [21.6, 15.9])
        turn(&walker, to: .pi)
        #expect(sheets(in: &walker, pictures: 50).isEmpty)
    }

    /// Event function 16 has Harry climb up to the clock tower, away from any floor. Function 15 has him climb down on
    /// the other end and lets him go to the floor.
    @Test func laddersLiftHarry() throws {
        var walker = try StoryWalker(Location(MapName(1, 0)), at: [-60, 64])
        let up = try play(slot: 16, in: &walker)
        #expect(up.failures == 0 && up.heights.upperBound > 3.4)
        #expect(walker.world.collision.ground(walker.world.player.groundPosition) == nil)

        walker = try StoryWalker(Location(MapName(1, 0)), at: [-60, 56])
        let down = try play(slot: 15, in: &walker), player = walker.world.player
        #expect(down.failures == 0 && down.heights.upperBound > 2)
        #expect(player.position.y == walker.world.collision.ground(player.groundPosition))
    }

    /// The lamps of the boiler switch are models that only add their light.
    @Test func lampsOfTheSwitchShine() throws {
        let objects = try #require(try TestDisc.map(Location(MapName(1, 0))).objects)
        for lamp in ["G_HIDE_I", "R_HIDE_I"] {
            let object = PlacedObject(model: lamp, position: .zero, turn: .zero)
            #expect(objects.batches(of: object).isEmpty, "\(lamp)")
            #expect(!objects.glows(of: object).isEmpty, "\(lamp)")
        }
    }

    // MARK: - Playing

    /// What a scene has shown.
    private struct Record {
        var sheets = Set<Sheet>()
        /// Those who have a model in the picture.
        var characters = Set<Int>()
        var heights: ClosedRange<Float>
        var failures = 0
    }

    private func play(slot: Int, in walker: inout StoryWalker) throws -> Record {
        let row = try #require(walker.world.visit?.story.events.first { $0.slot == slot })
        return try play(row, in: &walker)
    }

    /// Plays the scene of a row to its end, whatever else it asks for.
    private func play(_ row: MapEvent, in walker: inout StoryWalker) throws -> Record {
        for _ in 0..<30 { walker.world.advance(seconds: Self.picture, controls: [], running: false) }
        let event = MapEvent(
            row: row.row, requiredFlag: Self.starter, completeFlag: row.completeFlag,
            transitionFlags: row.transitionFlags, target: row.target, trigger: .tick, activation: .automatic,
            sound: row.sound, song: row.song)
        walker.world.play([event], flags: walker.world.events.flags.union([Self.starter]))
        let height = walker.world.player.position.y
        var record = Record(heights: height...height), hasBegun = false

        for picture in 0..<1500 {
            if picture.isMultiple(of: 12) { walker.world.interact() }
            walker.world.advance(seconds: Self.picture, controls: [], running: false)
            if walker.world.script != nil {
                hasBegun = true
                walker.world.events.clearFlag(Self.starter)
            }
            record.sheets.formUnion(walker.world.particles?.packets.map(\.sheet) ?? [])
            let actors = walker.world.visit?.program.actors.filter { $0.isVisible } ?? []
            record.characters.formUnion(
                actors.map(\.character).filter { walker.world.visit?.story.actor($0) != nil })
            record.failures = walker.world.visit?.program.failures ?? 0
            let height = walker.world.player.position.y
            record.heights = min(height, record.heights.lowerBound)...max(height, record.heights.upperBound)
            if hasBegun && walker.world.script == nil { return record }
        }
        Issue.record("The scene of row \(row.row) does not end.")
        return record
    }

    private func turn(_ walker: inout StoryWalker, to yaw: Float) {
        let place = walker.world.player.groundPosition
        walker.world.player.place(at: place, facing: yaw, collision: walker.world.collision)
    }

    private func sheets(in walker: inout StoryWalker, pictures: Int) -> Set<Sheet> {
        var result = Set<Sheet>()
        for _ in 0..<pictures {
            walker.world.advance(seconds: Self.picture, controls: [], running: false)
            result.formUnion(walker.world.particles?.packets.map(\.sheet) ?? [])
        }
        return result
    }
}
