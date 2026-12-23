import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private let step: Float = 1 / 120

private func close(_ a: Float, _ b: Float) -> Bool { abs((a - b).wrapped) < 0.001 }

@Test func intentReadsTheStickBeforeTheKeys() throws {
    let right = try #require(MoveIntent([.forward], stick: PlayerStick(tilt: [1, 0])))
    #expect(close(right.angle, .pi / 2))
    let keys = try #require(MoveIntent([.backward, .left], stick: .neutral))
    #expect(close(keys.angle, -.pi * 3 / 4) && keys.stick == .neutral)

    // The tilt becomes a forward tilt past the original dead zone, whatever its direction.
    let gentle = try #require(MoveIntent([], stick: PlayerStick(tilt: [0.3, 0])))
    #expect(gentle.stick.x == 0 && gentle.stick.isEngaged && -gentle.stick.y < 70)
    #expect(right.stick.y == -128)
    #expect(MoveIntent([.farView], stick: PlayerStick(tilt: [0.1, 0.1])) == nil)
    #expect(MoveIntent([.left, .right], stick: .neutral) == nil)
}

@Test(arguments: [Set([Control.forward]), [.right], [.backward], [.backward, .left]])
func steadyDirectionIgnoresTheSwingingCamera(controls: Set<Control>) throws {
    var steering = CameraSteering()
    let intent = try #require(MoveIntent(controls, stick: .neutral))
    var shot: Float = 0.5
    for _ in 0..<240 {
        let heading = steering.heading(for: intent, shot: shot, look: 0, seconds: step)
        #expect(close(try #require(heading).yaw, 0.5 + intent.angle))
        shot += 0.01
    }

    // A new press reads the current view.
    _ = steering.heading(for: nil, shot: shot, look: 0, seconds: step)
    let again = steering.heading(for: intent, shot: shot, look: 0.2, seconds: step)
    #expect(close(try #require(again).yaw, shot + 0.2 + intent.angle))
}

@Test func diagonalBendsThePathSlowly() throws {
    var steering = CameraSteering()
    let intent = try #require(MoveIntent([.forward, .right], stick: .neutral))
    _ = steering.heading(for: intent, shot: 0, look: 0, seconds: step)
    var last: Float = 0
    for index in 1...120 {
        // The shot turns at two radians per second.
        let heading = steering.heading(for: intent, shot: Float(index) * 2 * step, look: 0, seconds: step)
        last = try #require(heading).yaw
    }
    #expect(close(last, .pi / 4 + .pi / 3))
}

@Test func cutKeepsTheHeadingUntilTheDirectionChanges() throws {
    var steering = CameraSteering()
    let diagonal = try #require(MoveIntent([.forward, .right], stick: .neutral))
    let forward = try #require(MoveIntent([.forward], stick: .neutral))
    _ = steering.heading(for: diagonal, shot: 0, look: 0, seconds: step)
    for _ in 0..<60 {
        let heading = steering.heading(for: diagonal, shot: 2, look: 0, seconds: step)
        #expect(close(try #require(heading).yaw, .pi / 4))
    }

    let straight = steering.heading(for: forward, shot: 2, look: 0, seconds: step)
    #expect(close(try #require(straight).yaw, 2))
    steering.turnView(by: 0.3)
    let turned = steering.heading(for: forward, shot: 2, look: 0.3, seconds: step)
    #expect(close(try #require(turned).yaw, 2.3))
}

@Test func swingUsesUpTheLookOffset() {
    var look = CameraLook(style: .free)
    look.drag(horizontal: -1, vertical: 0)
    look.advance(seconds: step, moving: true, swing: 0.4)
    #expect(close(look.steeringYaw, 0.6))
    look.advance(seconds: step, moving: true, swing: -0.4)
    #expect(close(look.steeringYaw, 0.6))
    look.advance(seconds: step, moving: false, swing: 0.4)
    #expect(close(look.steeringYaw, 0.6))
    look.advance(seconds: step, moving: true, swing: 2)
    #expect(look.steeringYaw == 0)
}

@Test(.needsDisc, arguments: [Set([Control.forward]), [.right], [.backward], [.left]])
func harryWalksWhereTheKeyPointsOnScreen(controls: Set<Control>) throws {
    var world = World(map: try TestDisc.library().map(.opening))
    world.finishForExploration()
    world.movement = .cameraRelative
    let intent = try #require(MoveIntent(controls, stick: .neutral))
    let wanted = world.camera.yaw + intent.angle
    let start = try #require(world.visiblePlayer).groundPosition
    for _ in 0..<180 { world.advance(seconds: 1 / 120, controls: controls, running: false) }

    let player = try #require(world.visiblePlayer)
    #expect(abs((player.yaw - wanted).wrapped) < 0.02 && player.action == .walk)
    #expect(simd_distance(player.groundPosition, start) > 1)
    #expect(abs(((player.groundPosition - start).yaw - wanted).wrapped) < 0.4)
}

@Test(.needsDisc) func readyWeaponKeepsTheOriginalControls() throws {
    let disc = try TestDisc.library()
    let map = try disc.map(.opening, loadStory: false)
    func turn(_ style: MovementStyle, aiming: Bool) throws -> (yaw: Float, distance: Float) {
        var world = World(map: map, combatAssets: try CombatAssets(disc))
        world.movement = style
        if aiming {
            world.combatKey(.aim, down: true)
            for _ in 0..<60 { world.advance(seconds: 1 / 60, controls: [], running: false) }
        }
        let before = try #require(world.visiblePlayer)
        for _ in 0..<30 { world.advance(seconds: 1 / 60, controls: [.right], running: false) }
        let after = try #require(world.visiblePlayer)
        return ((after.yaw - before.yaw).wrapped, simd_distance(after.groundPosition, before.groundPosition))
    }

    let original = try turn(.original, aiming: true), relative = try turn(.cameraRelative, aiming: true)
    #expect(original == relative)
    let walking = try turn(.cameraRelative, aiming: false)
    #expect(walking.distance > 0.3 && walking.yaw > 1)
    #expect(try turn(.original, aiming: false).distance < 0.01)
}

@Test func rightStickFollowsTheSilentHill2Travel() {
    // Silent Hill 2 reads the travel from 38 to 104 of 128 on each axis.
    #expect(CameraLook.tilt(rightStick: [0.29, -0.29]) == .zero)
    #expect(CameraLook.tilt(rightStick: [0.82, -1]) == [1, -1])
    #expect(abs(CameraLook.tilt(rightStick: [71.0 / 128, 0]).x - 0.5) < 0.001)
}

@Test(.needsDisc) func limitedLookTurnsTheShotAndLetsItReturn() throws {
    var world = World(map: try TestDisc.library().map(.opening))
    world.finishForExploration()
    #expect(world.lookStyle == .limited)
    func run(_ controls: Set<Control> = []) {
        for _ in 0..<240 { world.advance(seconds: 1 / 120, controls: controls, running: false) }
    }
    func offset(from shot: CameraPose) -> SIMD2<Float> {
        SIMD2((world.camera.yaw - shot.yaw).wrapped, world.camera.pitch - shot.pitch) * 180 / .pi
    }

    run()
    let shot = world.camera
    world.glance = [1, 1]
    run()
    #expect(simd_distance(offset(from: shot), [25, -12]) < 0.1)
    #expect(world.camera.position == shot.position)
    // Dragging the scene belongs to the free look.
    world.look(horizontal: 1, vertical: 0)
    #expect(simd_distance(offset(from: shot), [25, -12]) < 0.1)

    world.glance = .zero
    run()
    #expect(offset(from: shot) == .zero)

    // Looking ahead opens the wide range, as holding the view button does in Silent Hill 2.
    run([.farView])
    let ahead = world.camera
    world.glance = [-1, 0]
    run([.farView])
    #expect(simd_distance(offset(from: ahead), [-60, 0]) < 0.5)
}

@Test(.needsDisc) func originalLookIgnoresThePlayer() throws {
    var world = World(map: try TestDisc.library().map(.opening))
    world.finishForExploration()
    world.lookStyle = .original
    var untouched = world
    world.glance = [1, 1]
    world.look(horizontal: 1, vertical: 1)
    for _ in 0..<60 {
        world.advance(seconds: 1 / 120, controls: [], running: false)
        untouched.advance(seconds: 1 / 120, controls: [], running: false)
    }
    #expect(world.camera.yaw == untouched.camera.yaw && world.camera.pitch == untouched.camera.pitch)
    #expect(world.camera.position == untouched.camera.position)
}

@Test(.needsDisc) func glanceDoesNotSteerHarry() throws {
    let map = try TestDisc.library().map(.opening)
    func yaw(glance: SIMD2<Float>) throws -> Float {
        var world = World(map: map)
        world.finishForExploration()
        world.movement = .cameraRelative
        world.glance = glance
        for _ in 0..<60 { world.advance(seconds: 1 / 120, controls: [], running: false) }
        for _ in 0..<60 { world.advance(seconds: 1 / 120, controls: [.forward], running: false) }
        return try #require(world.visiblePlayer).yaw
    }
    #expect(try yaw(glance: [1, 0]) == yaw(glance: .zero))
}
