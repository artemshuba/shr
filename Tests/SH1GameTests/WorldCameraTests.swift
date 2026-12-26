import SH1TestSupport
@testable import SH1Assets
import SHCore
import simd
import Testing
@testable import SH1Game

/// The shots that the functions of a map choose while Harry walks. Every number is from the reference, with its y and
/// z turned around.
@Suite(.needsDisc)
struct WorldCameraTests {
    struct Shot: Sendable {
        let eye, target: SIMD3<Float>

        /// Whether the camera stands there and looks that way.
        func isShown(by pose: CameraPose) -> Bool { fits(pose, distance: tolerance, angle: tolerance) }

        /// Whether the camera has glided there. vcRenewalCamData stops the eye 0.1 m before its place, and the view
        /// goes past the target a little.
        func isReached(by pose: CameraPose) -> Bool { fits(pose, distance: 0.1 + tolerance, angle: 0.05) }

        private func fits(_ pose: CameraPose, distance: Float, angle: Float) -> Bool {
            let way = simd_normalize(target - eye)
            return simd_distance(pose.position, eye) < distance && simd_dot(CameraView(pose).forward, way) > cos(angle)
        }
    }

    /// Metres and radians. The view of the original has 4096 steps in a turn.
    private static let tolerance: Float = 0.01
    private static let step = 1.0 / 60
    /// More than a picture of the original, so that its functions have seen Harry, and one more tick for the camera.
    private static let picture = 4

    // MARK: - The staircase of the lighthouse

    private static let lighthouse = MapName(6, 2)
    /// The middle of the staircase, and how far from it Harry walks.
    private static let tower = SIMD2<Float>(-20, 20), radius: Float = 1
    /// The way down from the room with the lamp.
    private static let ladder = SIMD2<Float>(61, 20)
    /// The shot from above has its eye here, and looks down along the staircase.
    private static let lowestEye: Float = 9.65

    private static func shotOnStaircase(harry height: Float) -> Shot {
        // Below a height of -3.2 m the camera looks up from the entrance.
        guard height >= -3.2 else { return Shot(eye: [-19.05, -1.41, 18.46], target: [-19.85, -3.46, 21.8]) }

        let eye = min(height + 3.56, lowestEye)
        return Shot(eye: [-20, eye, 20.01], target: [-20, eye - 2, 19.99])
    }

    /// Harry walks around the middle of the staircase, up or down.
    ///
    /// - Returns: The heights before and after a cut.
    private static func climb(_ world: inout World, by turn: Float, steps: Int) -> [SIMD2<Float>] {
        let start = world.player.groundPosition - tower
        var angle = atan2(start.x, start.y), cuts = [SIMD2<Float>]()
        for _ in 0..<steps {
            let height = world.player.position.y, eye = world.camera.position
            angle += turn
            world.player.place(
                at: tower + SIMD2(sin(angle), cos(angle)) * radius, facing: 0, collision: world.collision)
            run(&world, steps: 1)
            // The eye rises with Harry by no more than this in one step.
            if simd_distance(world.camera.position, eye) > 0.5 { cuts.append([height, world.player.position.y]) }
        }
        return cuts
    }

    @Test func staircaseHasTwoShots() throws {
        var world = try Self.world(Self.lighthouse, at: Self.tower + [0, Self.radius])
        // The first picture already has the shot.
        #expect(Self.shotOnStaircase(harry: world.player.position.y).isShown(by: world.camera))
        #expect(world.roadCamera.isDirected)

        // Past the entrance, where a jump of this test can end on the floor of another turn of the stairs.
        _ = Self.climb(&world, by: 0.02, steps: 95)
        for (turn, steps) in [(Float(0.02), 800), (-0.02, 790)] {
            let cuts = Self.climb(&world, by: turn, steps: steps), cut = try #require(cuts.first)
            #expect(cuts.count == 1)
            #expect((min(cut.x, cut.y) - 0.1...max(cut.x, cut.y) + 0.1).contains(-3.2))
            // The eye glides after Harry and catches up as he stands still.
            Self.run(&world, steps: 240)
            #expect(Self.shotOnStaircase(harry: world.player.position.y).isReached(by: world.camera))
        }
    }

    /// The function does not give the camera back. The doors do, because the camera starts over behind them.
    @Test func roadTakesOverOutsideTheTower() throws {
        var world = try Self.world(Self.lighthouse, at: Self.tower + [0, Self.radius])
        let doors = try #require(world.map.story).playableRows.compactMap { row -> (MapEvent, isInside: Bool)? in
            guard case .room(let entry) = row.target else { return nil }

            return (row, simd_distance(entry.position, Self.tower) < 2 * Self.radius)
        }
        let wayOut = try #require(doors.first { !$0.isInside }).0, wayIn = try #require(doors.first { $0.isInside }).0

        #expect(world.roadCamera.isDirected)
        try Self.pass(wayOut, in: &world)
        #expect(!world.roadCamera.isDirected && world.visit?.shot.eye == nil)
        #expect(simd_distance(world.camera.position, world.player.position) < 10)

        // The function of the map knows by this place that Harry comes from above.
        world.player.place(at: Self.ladder, facing: 0, collision: world.collision)
        Self.run(&world)
        try Self.pass(wayIn, in: &world)
        Self.run(&world)
        #expect(world.player.position.y > 5)
        #expect(Self.shotOnStaircase(harry: world.player.position.y).isShown(by: world.camera))
    }

    /// Harry goes through a door, whatever it wants from him.
    private static func pass(_ door: MapEvent, in world: inout World) throws {
        let row = MapEvent(
            row: door.row, requiredFlag: 0, completeFlag: 0, transitionFlags: door.transitionFlags,
            target: door.target, trigger: .tick, activation: .automatic, sound: door.sound, song: door.song)
        world.play([row], flags: world.events.flags)
        guard case .room(let entry) = door.target else { return }

        /// Ten seconds.
        let patience = 600
        for _ in 0..<patience where simd_distance(world.player.groundPosition, entry.position) > 0.1 {
            run(&world, steps: 1)
        }
        try #require(simd_distance(world.player.groundPosition, entry.position) < 0.1)
        world.play([], flags: world.events.flags)
    }

    /// The button shows the staircase through Harry's eyes, and lets the shot come back when it is up.
    @Test(arguments: [false, true]) func staircaseHasSelfView(isReversed: Bool) throws {
        var world = try Self.world(Self.lighthouse, at: Self.tower + [0, Self.radius])
        world.options.usesSelfView = true
        world.options.reversesView = isReversed
        let shows: Set<Control> = isReversed ? [] : [.farView], hides: Set<Control> = isReversed ? [.farView] : []

        Self.run(&world, steps: 30, controls: hides)
        let shot = Self.shotOnStaircase(harry: world.player.position.y)
        #expect(shot.isShown(by: world.camera) && !world.roadCamera.isSelfView)

        Self.run(&world, controls: shows)
        #expect(world.roadCamera.isSelfView && !world.roadCamera.isDirected)
        #expect(simd_distance(world.camera.position, world.player.position + [0, 1.6, 0]) < 0.5)

        // No cut on the way back.
        Self.run(&world, controls: hides)
        #expect(world.roadCamera.isDirected && !shot.isShown(by: world.camera))

        Self.run(&world, steps: 600, controls: hides)
        #expect(shot.isReached(by: world.camera))
    }

    /// The other option looks ahead, which a shot does not allow.
    @Test func staircaseIgnoresLookingAhead() throws {
        var world = try Self.world(Self.lighthouse, at: Self.tower + [0, Self.radius])
        Self.run(&world, steps: 30, controls: [.farView])
        #expect(Self.shotOnStaircase(harry: world.player.position.y).isShown(by: world.camera))
    }

    // MARK: - Other maps

    /// The locker room without a scene: one shot goes along with Harry, the other one stands still.
    @Test func lockerRoomFollowsHarry() throws {
        let map = MapName(1, 3), aisle = SIMD2<Float>(-59, -19.5), corner = SIMD2<Float>(-60.5, -19.5)
        var world = try Self.world(map, at: aisle)
        func followingShot() -> Shot {
            let z = world.player.position.z
            return Shot(eye: [-61.18, 3, z - 0.49], target: [-58.48, 0.31, z + 0.72])
        }

        #expect(followingShot().isShown(by: world.camera))
        world.player.place(at: aisle + [0, -1], facing: 0, collision: world.collision)
        Self.run(&world)
        // The eye goes after him with its inertia.
        #expect(!followingShot().isReached(by: world.camera))
        Self.run(&world, steps: 240)
        #expect(followingShot().isReached(by: world.camera))

        world.player.place(at: corner, facing: 0, collision: world.collision)
        Self.run(&world)
        #expect(Shot(eye: [-58.48, 1.88, -22.3], target: [-60.88, 1.23, -19.16]).isShown(by: world.camera))

        // The room in front of the lockers has its road.
        world.player.place(at: [-56, -19.5], facing: 0, collision: world.collision)
        Self.run(&world)
        #expect(!world.roadCamera.isDirected)
    }

    /// Between two scenes at the locker the eye cuts at once, and the view turns after it.
    @Test func lockerRoomCutsOnlyTheEye() throws {
        let start = 100, end = 104
        var world = try Self.world(MapName(1, 3), at: [-59, -19.5], flags: [start])
        #expect(!world.roadCamera.isDirected)

        world.events.setFlag(end)
        Self.run(&world)
        let z = min(world.player.position.z, -18.5), shot = Shot(eye: [-60.63, 4.14, -17.42], target: [-60, 0, z])
        #expect(simd_distance(world.camera.position, shot.eye) < Self.tolerance)
        #expect(!shot.isReached(by: world.camera))
        Self.run(&world, steps: 240)
        #expect(shot.isReached(by: world.camera))
    }

    /// The function gives the camera back in the same picture if Harry has left the lockers. That cuts the view too.
    @Test func lockerRoomCutsAllAsHarryLeaves() throws {
        let flags: Set<Int> = [100, 107], shotFlag = 104
        var world = try Self.world(MapName(1, 3), at: [-59, -19.5], flags: flags)
        #expect(world.roadCamera.isDirected)

        world.events.setFlag(shotFlag)
        world.player.place(at: [-56, -19.5], facing: 0, collision: world.collision)
        Self.run(&world)
        let z = min(world.player.position.z, -18.5)
        #expect(Shot(eye: [-60.63, 4.14, -17.42], target: [-60, 0, z]).isShown(by: world.camera))
    }

    /// The altar of the church, until Harry has the key of the drawbridge.
    @Test func altarHasAShot() throws {
        let map = MapName(2, 1), altar = SIMD2<Float>(20, -23.9)
        let shot = Shot(eye: [19.57, 2.91, -23.91], target: [20.69, -0.92, -24.22])
        var world = try Self.world(map, at: altar + [0, 3])
        #expect(!world.roadCamera.isDirected)

        world.player.place(at: altar, facing: 0, collision: world.collision)
        Self.run(&world)
        #expect(shot.isShown(by: world.camera))

        // It stays a little longer than it takes to begin.
        world.player.place(at: altar + [0, 0.8], facing: 0, collision: world.collision)
        Self.run(&world)
        #expect(shot.isShown(by: world.camera))
        world.player.place(at: altar + [0, 1.5], facing: 0, collision: world.collision)
        Self.run(&world)
        #expect(!world.roadCamera.isDirected && !shot.isShown(by: world.camera))
    }

    /// func_800D6C88: the road sets out from a shot of the boiler room if Harry arrives at this very place.
    @Test func schoolBeginsWithAShot() throws {
        // The function compares the Q12 numbers.
        let map = MapName(1, 6), place = SIMD2<Float>(87_859, 62_504) / 4096, eye = SIMD3<Float>(21.69, 2.38, 19.16)
        var world = try Self.world(map, at: place)
        #expect(simd_distance(world.camera.position, eye) < Self.tolerance && !world.roadCamera.isDirected)
        Self.run(&world, steps: 60)
        #expect(simd_distance(world.camera.position, eye) > 0.1)

        world = try Self.world(map, at: place + [0.1, 0])
        #expect(simd_distance(world.camera.position, eye) > 0.1)
    }

    // MARK: - Fights whose camera SHR moves

    /// func_800E15FC: the eye goes around the middle of the tent, and what the function of the map asks for is ignored.
    @Test func carouselHasOneCamera() throws {
        let middle = SIMD2<Float>(20, -100), way: Float = 5.5, height: Float = 2.4
        var walker = try StoryWalker(.carousel, at: [25, -100], flags: [440])
        #expect(walker.play(for: 240) { $0.boss is MonsterCybil && $0.world.carousel != nil })

        let ignored = walker.world.visit?.shot.eye
        for place in [SIMD2<Float>(15, -100), [20, -95]] {
            walker.world.player.place(at: place, facing: 0, collision: walker.world.collision)
            walker.play(for: 1) { _ in false }
            let eye = walker.world.camera.position
            #expect(abs(simd_distance([eye.x, eye.z], middle) - way) < Self.tolerance)
            #expect(abs(eye.y - height) < Self.tolerance)
            #expect(walker.world.visit?.shot.eye == ignored)
        }
    }

    /// func_800E14DC: the camera belongs to the road until the player looks ahead.
    @Test func lastFightHasOneCamera() throws {
        var walker = try StoryWalker(.nowhere, at: [139.7, 101.1])
        #expect(walker.play(for: 240) { $0.boss is MonsterIncubator && $0.world.lastFight != nil })

        Self.run(&walker.world, steps: 30)
        #expect(!walker.world.roadCamera.isDirected)
        Self.run(&walker.world, steps: 30, controls: [.farView])
        #expect(walker.world.roadCamera.isDirected && walker.world.visit?.shot.eye == nil)
    }

    // MARK: - Harry in a map

    private static func world(
        _ name: MapName, at place: SIMD2<Float>, yaw: Float = 0, flags: Set<Int> = []
    ) throws -> World {
        let save = StorySave(
            flags: flags, position: place, yaw: yaw, belongings: Belongings(), condition: StoryCondition())
        var world = World(
            map: try TestDisc.map(Location(name)), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: save)
        // No scene interferes.
        world.play([], flags: flags)
        return world
    }

    private static func run(_ world: inout World, steps: Int = picture, controls: Set<Control> = []) {
        for _ in 0..<steps { world.advance(seconds: step, controls: controls, running: false) }
    }
}
