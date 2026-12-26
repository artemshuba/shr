import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Harry at one moment of a demo of the original.
private struct Moment {
    /// Q12, half a centimetre.
    private static let tolerance = 20

    /// How many records are over.
    let records: Int
    /// The number of the map, as a save has it.
    let map: Int
    /// Q12, as the original holds them.
    let place: SIMD3<Int>
    let yaw, health: Int

    init(_ records: Int, map: Int, _ place: SIMD3<Int>, yaw: Int, health: Int = 409600) {
        self.records = records
        self.map = map
        self.place = place
        self.yaw = yaw
        self.health = health
    }

    init(_ world: World) {
        records = world.demo?.record ?? 0
        map = MapName.all.firstIndex(of: world.map.location.name) ?? -1
        place = CombatSpace.native(world.player.position)
        yaw = GroanerMovement.units(world.player.yaw) & 4095
        health = world.encounter?.scene.injury.health ?? 0
    }

    func isNear(_ other: Self) -> Bool {
        let gap = place &- other.place
        return max(abs(gap.x), abs(gap.y), abs(gap.z)) <= Self.tolerance
            && (records, map, yaw, health) == (other.records, other.map, other.yaw, other.health)
    }
}

/// The demos of the PAL disc in the world itself, from the first record to the last.
struct DemoTests {
    /// Read from the memory of SLES-01514 while PCSX-Redux played the demos of the main menu. In the first three, a
    /// fight goes its own way some time after the last moment here, and Harry lives in the end as well.
    private static let moments: [Int: [Moment]] = [
        0xc: [
            Moment(599, map: 10, [754082, 0, 497455], yaw: 585),
            Moment(1199, map: 10, [756377, -608, 442578], yaw: 3820, health: 368140),
        ],
        0xd: [
            Moment(599, map: 10, [-887008, -1232, 567711], yaw: 3601),
            Moment(879, map: 10, [-889474, -1232, 581193], yaw: 1333),
        ],
        0x3: [
            Moment(599, map: 10, [-988755, 0, -796542], yaw: 2071),
            Moment(939, map: 10, [-973635, -1104, -909126], yaw: 3041),
        ],
        // This one goes on from the locker room to the floor above, and ends on the paper map.
        0x5: [
            Moment(699, map: 5, [-64994, 0, -217306], yaw: 155),
            Moment(1299, map: 5, [253952, -16, 289996], yaw: 3072),
            Moment(1699, map: 6, [-249693, 3568, -70451], yaw: 1024),
            Moment(1899, map: 6, [-114100, 0, -45056], yaw: 1024),
            Moment(2047, map: 6, [-83533, 0, -45056], yaw: 1024),
        ],
    ]

    @Test(.needsDisc, arguments: DemoRecording.titleSequence)
    func demoFollowsTheOriginal(_ id: Int) throws {
        let recording = try TestDisc.library().demoRecording(id), moments = try #require(Self.moments[id])
        var world = try start(recording), seen = [Moment](), now = Moment(world)
        // Four minutes, which no demo takes.
        for _ in 0..<(240 * 50) where !world.isDemoOver {
            // What a record leaves behind is there until the next one begins.
            world.advance(seconds: 1.0 / 50, controls: [.forward], running: true)
            let next = Moment(world)
            if next.records != now.records, moments.contains(where: { $0.records == now.records }) { seen.append(now) }
            now = next
            if let location = world.nextLocation { world = try goOn(with: world, in: location) }
        }

        #expect(seen.count == moments.count && zip(seen, moments).allSatisfy { $0.isNear($1) }, "\(seen)")
        #expect(world.demo?.record == recording.frames.count && now.health > 0 && world.gameOver == nil)
        #expect((world.mapScreen != nil) == (id == 0x5))
    }

    private func start(_ recording: DemoRecording) throws -> World {
        let location = try #require(Location(mapID: recording.map))
        var world = World(
            map: try TestDisc.map(location), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: StorySave(recording))
        world.fadeIn()
        world.play(recording)
        return world
    }

    private func goOn(with departed: World, in location: Location) throws -> World {
        var world = World(
            map: try TestDisc.map(location), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: departed.departure)
        world.fadeIn()
        world.continueDemo(of: departed)
        return world
    }
}
