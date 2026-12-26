import SH1TestSupport
import SHCore
@testable import SH1Assets
import Foundation
import simd
import Testing
@testable import SH1Game

@Test func freeCameraHandlesIdleAndConflictingInput() {
    let empty = MapScene(
        opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: [], foliage: nil, location: .cafe,
        batches: [], instances: 0)
    var world = World(map: empty)
    world.controlHarry(false)
    let start = world.camera.position
    world.advance(seconds: .infinity, controls: [.forward], running: false)
    world.advance(seconds: 0.05, controls: [.left, .right, .forward, .backward], running: false)
    #expect(world.camera.position == start)
    world.look(horizontal: 0.4, vertical: 0)
    world.advance(seconds: 1, controls: [.forward], running: false)
    let moved = world.camera.position
    #expect(abs(simd_distance(start, moved) - 1.9 * 0.05) < 0.0001)
    world.advance(seconds: 0.05, controls: [], running: false)
    #expect(world.camera.position == moved)
}

/// Swift Testing takes the values of a failed expectation apart. With the parts of a world it never came to an end.
@Test(.needsDisc)
func failedExpectationsDoNotTakeWorldsApart() throws {
    let map = try TestDisc.map(.cafe), assets = try TestDisc.combatAssets()
    let world = World(map: map, combatAssets: assets, isPractice: false)
    let parts = [Mirror(reflecting: world), Mirror(reflecting: map), Mirror(reflecting: assets)].map(\.children.count)
    #expect(parts == [0, 0, 0])
}

@Test(.needsDisc)
func cameraModesAndReset() throws {
    var world = World.town(try TestDisc.map(.town))
    world.lookStyle = .free
    let spawn = try #require(world.visiblePlayer?.position)
    #expect(abs(world.defaultFOV - 53.130) < 0.001)
    #expect(world.camera.position.x == 15)
    var automatic = world
    world.look(horizontal: 0.6, vertical: 0)
    for second in 1...3 {
        for _ in 0..<60 {
            world.advance(seconds: 1 / 60, controls: [.forward], running: false)
            automatic.advance(seconds: 1 / 60, controls: [.forward], running: false)
        }
        let offset = world.camera.yaw - automatic.camera.yaw
        if second == 1 { #expect(abs(offset + 0.6) < 0.001) } else { #expect(abs(offset) < 0.01) }
    }
    #expect(world.camera.position == automatic.camera.position)
    let moved = try #require(world.visiblePlayer?.position)
    #expect(moved.z < spawn.z)
    let previous = world.camera.position
    world.controlHarry(false)
    #expect(world.visiblePlayer == nil)
    #expect(world.camera.position == previous)
    #expect(world.defaultFOV == 66)
    world.advance(seconds: 0.05, controls: [.right, .forward], running: false)
    let after = world.camera.position
    #expect(abs(simd_distance(after, previous) - 0.3) < 0.001)
    world.advance(seconds: 0.05, controls: [], running: false)
    #expect(world.camera.position == after)
    world.reset()
    #expect(world.camera.position == [18.7, 1.65, -51.5])
    world.controlHarry(true)
    #expect(world.visiblePlayer?.position == moved)
    world.reset()
    #expect(world.visiblePlayer?.position == spawn)
    #expect(world.visiblePlayer?.action == .idle)
}

@Test(.needsDisc)
func cafeControlAndCamera() throws {
    var world = World(map: try TestDisc.map(.cafe, loadStory: false))
    func step(_ count: Int, _ controls: Set<Control>, run: Bool = false) {
        for _ in 0..<count { world.advance(seconds: 1 / 60, controls: controls, running: run) }
    }
    let spawn = try #require(world.visiblePlayer)
    #expect(spawn.position == [1.91015625, 0, -270.0625])
    #expect(abs(spawn.yaw + 170 * .pi / 180) < 0.001)
    #expect(spawn.action == .idle)
    world.lookStyle = .free
    let eye = world.camera.position
    #expect(eye.x == 3.5625 && eye.y == 1.8125)
    let yaw = world.camera.yaw
    world.look(horizontal: 0.35, vertical: 2)
    #expect(world.camera.position == eye)
    #expect(abs(world.camera.yaw - yaw + 0.35) < 0.001)
    #expect(world.visiblePlayer?.position == spawn.position)

    // Square up to the aisle, sidestep away from the door and turn to the radio.
    world.reset()
    step(4, [.left])
    step(34, [.stepLeft], run: true)
    #expect(world.visiblePlayer?.action == .runLeft)
    step(28, [.stepLeft, .stepRight])
    step(30, [.forward], run: true)
    #expect(world.visiblePlayer?.action == .run)
    #expect(world.camera.position.x == 3.5625)
    step(16, [.forward], run: true)
    #expect(world.camera.position.x == 6.0625)
    let moved = try #require(world.visiblePlayer?.position)
    // He is in the middle of a hop, which he finishes where he stops.
    #expect(moved.z < -271.8 && (0.001..<0.08).contains(moved.y))
    step(1, [])
    #expect(world.visiblePlayer?.action == .idle)
    let stopped = try #require(world.visiblePlayer?.position)
    #expect(stopped.x == moved.x && stopped.z == moved.z && stopped.y != moved.y)
    step(15, [])
    let landed = try #require(world.visiblePlayer?.position)
    #expect(landed == [moved.x, 0, moved.z])

    world.controlHarry(false)
    #expect(world.visiblePlayer == nil)
    world.look(horizontal: 0.35, vertical: 2)
    #expect(world.camera.pitch == 1.5)
    let y = world.camera.position.y
    step(3, [.stepRight])
    #expect(world.camera.position.y > y)
    world.reset()
    #expect(world.camera.position == [3.4, 1.55, -265.9])
    world.controlHarry(true)
    #expect(world.visiblePlayer?.position == landed)
    world.reset()
    #expect(world.visiblePlayer?.position == spawn.position && world.camera.position == eye)

    // Walk to the flashlight end, then strafe against the counter.
    step(4, [.left])
    step(34, [.stepLeft], run: true)
    step(118, [.forward])
    #expect(world.visiblePlayer?.action == .walk)
    step(60, [.stepLeft], run: true)
    step(15, [])
    let atBar = try #require(world.visiblePlayer?.position)
    #expect((4.6...4.66).contains(atBar.x) && atBar.y == 0)
    #expect(world.camera.position.x == 4 && world.camera.position.y == 2.0625)
}

@Test(.needsDisc)
func cafeFurnitureAndPerimeter() throws {
    let map = try TestDisc.map(.cafe)
    let grid = TownCollision(map: map)
    #expect(map.barriers.count == 116)
    #expect(grid.ground([-2, -269.5]) == nil)
    func walk(_ start: SIMD2<Float>, _ delta: SIMD2<Float>) -> SIMD2<Float> {
        (0..<120).reduce(start) { p, _ in grid.move(p, delta) }
    }
    // Door mat is walkable right up to the closed door. Seats at either
    // side of the main aisle stop the character before the larger furniture.
    let door = walk([3.5, -269.5], [-0.04, 0])
    #expect((0.99...1.02).contains(door.x))
    let chair = walk([3.5, -267.5], [-0.04, 0])
    #expect((3.2...3.3).contains(chair.x))
    let stool = walk([3.5, -270.5], [0.04, 0])
    #expect((3.87...3.94).contains(stool.x))
    let pinball = walk([3.6, -270], [0, 0.04])
    #expect(abs(pinball.y + 266.75) < 0.01)
    let farWall = walk([4, -271], [0, -0.04])
    #expect(abs(farWall.y + 274.75) < 0.01)
}

@Test(.needsDisc)
func presentationFollowsUnevenFramesBetweenFixedSteps() throws {
    var world = World(map: try TestDisc.map(.opening))
    world.finishForExploration()
    for _ in 0..<90 {
        world.advance(seconds: 1 / 60, controls: [.forward], running: false)
    }
    // Alternate zero and two simulation steps per frame, crossing a walk loop.
    for i in 0..<160 {
        let dt = (i.isMultiple(of: 2) ? 0.75 : 1.25) / 120
        let old = world.presentation
        let start = try #require(old.player)
        world.advance(seconds: dt, controls: [.forward], running: false)
        let frame = world.presentation
        let actor = try #require(frame.player)
        let distance = simd_distance(start.position, actor.position)
        #expect(abs(distance - 1.4 * Float(dt)) < 0.00004)
        #expect(frame.camera.position != old.camera.position)
        #expect(actor.sample != start.sample)
    }
    world.controlHarry(false)
    #expect(world.presentation.player == nil)
    #expect(world.presentation.camera.position == world.camera.position)
    world.controlHarry(true)
    #expect(world.presentation.player?.position == world.visiblePlayer?.position)
    world.reset()
    #expect(world.presentation.camera.position == world.camera.position)
}
