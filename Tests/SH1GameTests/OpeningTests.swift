import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func openingPlayback() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let map = try disc.map(.opening)
    let track = try #require(map.opening)
    #expect(track.keys.count == 73)
    #expect(track.keys[36].position == track.keys[39].position)
    #expect(track.keys[63].position == track.keys[66].position)
    #expect(track.keys[36].eye != track.keys[39].eye)
    let hero = try disc.model("HERO")
    let search = hero.positions(sample: PoseSample(frame: 944), opening: track)
    #expect(search != hero.positions(frame: 567))
    #expect(search != hero.positions(sample: PoseSample(frame: 952), opening: track))
    #expect(search.allSatisfy { simd_length($0) < 400 })

    var world = World(map: map)
    let first = try #require(world.visiblePlayer)
    #expect(first.position == SIMD3<Float>(-1558,0,-39546) / 256)
    #expect(world.camera.position == SIMD3<Float>(-1539,207,-40297) / 256)
    let camera = world.camera
    world.look(horizontal: 1.1, vertical: 0.3)
    #expect(world.camera.yaw == camera.yaw)
    for _ in 0..<180 { world.advance(seconds: 1/60, controls: [.forward,.left], running: true) }
    let actor = try #require(world.visiblePlayer)
    #expect(actor.yaw == Float.pi)
    #expect(actor.sample.frame == 927)
    #expect(world.opening?.subtitle != nil)
    #expect(world.camera.position != camera.position)
    var skipped = world
    skipped.skipOpening()
    #expect(skipped.opening == nil)
    for _ in 0..<1010 { world.advance(seconds: 1/60, controls: [], running: false) }
    #expect(world.opening == nil)
    let last = try #require(world.visiblePlayer)
    #expect(last.position == SIMD3<Float>(-1554,0,-39157) / 256)
    #expect(last.position == skipped.visiblePlayer?.position)
    #expect(last.yaw == skipped.visiblePlayer?.yaw)
    #expect(last.action == .idle)
    #expect(world.camera.position == skipped.camera.position)
    for _ in 0..<60 { world.advance(seconds: 1/60, controls: [.forward], running: false) }
    #expect(try #require(world.visiblePlayer).position.z > last.position.z + 1)
    world.reset()
    #expect(world.visiblePlayer?.position == first.position)
    #expect(world.camera.position == camera.position)
    world.controlHarry(false)
    #expect(world.visiblePlayer == nil && world.opening == nil)
    world.controlHarry(true)
    #expect(world.visiblePlayer?.position == last.position)

    // The broken jeep lies behind Harry, across the FF04/FF05 seam.
    for _ in 0..<460 { world.advance(seconds: 0.1, controls: [.backward], running: false) }
    #expect(try #require(world.visiblePlayer).position.z < -204)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func openingChaseCamera() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    var world = World(map: try disc.map(.opening))
    world.skipOpening()
    let eye = world.camera
    #expect(abs(world.defaultFOV - 55.959) < 0.001)
    #expect(simd_distance(eye.position, [-5.551,2.5,-155.402]) < 0.002)
    #expect(abs(eye.yaw + 2.982) < 0.002)
    #expect(abs(eye.pitch - 0.378) < 0.002)
    for _ in 0..<120 { world.advance(seconds: 1/60, controls: [], running: false) }
    #expect(world.camera.position == eye.position)
    #expect(world.camera.pitch == eye.pitch)
    world.look(horizontal: 0.3, vertical: 0.12)
    #expect(abs(world.camera.yaw - eye.yaw + 0.3) < 0.001)
    world.reset()
    world.skipOpening()
    #expect(world.camera.position == eye.position)
    #expect(world.camera.yaw == eye.yaw)
    var nearest: Float = .infinity
    var fastest: Float = 0
    for i in 0..<240 {
        let start = world.camera.position
        world.advance(seconds: 1/60, controls: i == 0 ? [.stepLeft, .stepRight] : [], running: false)
        let player = try #require(world.visiblePlayer)
        let delta = world.camera.position - player.position
        nearest = min(nearest, hypot(delta.x, delta.z))
        fastest = max(fastest, simd_distance(start, world.camera.position) * 60)
    }
    #expect(nearest > 1)
    #expect(fastest < 6.4)
    #expect(world.camera.position.z > eye.position.z)
}
