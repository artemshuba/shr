@testable import DiscKit
import Foundation
import simd
import Testing
@testable import SHRGame

@Test func freeCameraHandlesIdleAndConflictingInput() {
    let empty = MapScene(barriers: [], foliage: nil, location: .cafe, batches: [], instances: 0)
    var world = World(map: empty)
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

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func cameraModesAndReset() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    var world = World(map: try disc.map(.town))
    let spawn = try #require(world.visiblePlayer?.position)
    #expect(world.defaultFOV == 49)
    world.look(horizontal: 0.6, vertical: 0)
    for _ in 0..<60 { world.advance(seconds: 1/60, controls: [.forward], running: false) }
    #expect(abs(world.camera.yaw + 0.6) < 0.001)
    for _ in 0..<60 { world.advance(seconds: 1/60, controls: [.forward], running: false) }
    #expect(abs(world.camera.yaw) < 0.01)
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

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func cafeHasOnlyFreeCamera() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    var world = World(map: try disc.map(.cafe))
    world.controlHarry(true)
    #expect(!world.controlling)
    let start = world.camera.position
    world.look(horizontal: 0.35, vertical: 2)
    #expect(world.camera.pitch == 1.5)
    world.advance(seconds: 0.05, controls: [.stepRight], running: false)
    #expect(world.camera.position.y > start.y)
    world.reset()
    #expect(world.camera.position == start)
}
