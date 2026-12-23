import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Combat Test with camera-relative movement, driven by the left stick.
private struct Street {
    var world: World
    var player: TownPlayer { get throws { try #require(world.visiblePlayer) } }

    init(free: Bool) throws {
        let disc = try TestDisc.library()
        world = World(map: try disc.map(.opening, loadStory: false), combatAssets: try CombatAssets(disc))
        world.movement = .cameraRelative
        world.assist.promptGait = free
        world.assist.steersFreely = free
        world.assist.tracksTargets = free
        run(30)
    }

    mutating func run(_ frames: Int, _ tilt: SIMD2<Float> = .zero, running: Bool = false) {
        for _ in 0..<frames {
            world.advance(seconds: 1 / 60, controls: [], stick: PlayerStick(tilt: tilt), running: running)
        }
    }
}

@Test(.needsDisc, arguments: [Float(-1), 1])
func freeSteeringRunsAcrossTheScreen(side: Float) throws {
    func run(free: Bool) throws -> (turn: Float, swing: Float) {
        var street = try Street(free: free)
        let view = street.world.camera.yaw, start = try street.player.groundPosition
        street.run(12, [side, 0], running: true)
        let turn = abs((try street.player.yaw - view - side * .pi / 2).wrapped)
        street.run(48, [side, 0], running: true)
        let travel = try street.player.groundPosition - start
        let across = travel.x * cos(view) + travel.y * sin(view)
        #expect(across * side > 2.5 && abs(across) > simd_length(travel) * 0.95)
        return (turn, abs((street.world.camera.yaw - view).wrapped))
    }

    let original = try run(free: false), free = try run(free: true)
    #expect(free.turn < 0.1 && free.turn <= original.turn)
    #expect(free.swing < original.swing * 0.7)
}

@Test(.needsDisc) func throwingTheStickAcrossKeepsHarryRunning() throws {
    for free in [false, true] {
        var street = try Street(free: free)
        street.run(90, [-1, 0], running: true)
        var slowest = try street.player.speed
        for tilt in [SIMD2<Float>](repeating: .zero, count: 4) + [SIMD2<Float>](repeating: [1, 0], count: 30) {
            street.run(1, tilt, running: true)
            slowest = min(slowest, try street.player.speed)
        }
        #expect((slowest > 3) == free)
    }
}

@Test(.needsDisc) func stickLeadsAReadyWeaponWithoutATarget() throws {
    let disc = try TestDisc.library()
    let map = try disc.map(.opening, loadStory: false), assets = try CombatAssets(disc)
    let start = try #require(World(map: map, combatAssets: assets).visiblePlayer)
    let collision = TownCollision(map: map)

    /// Aims for a second on an empty street, then tilts the stick to Harry's right for another.
    func walk(free: Bool) -> (distance: Float, turn: Float, phase: WeaponPhase) {
        var scene = CombatScene(collision: collision, rig: CombatRig(assets), spawns: [])
        var player = start, assist = ControlAssist()
        assist.steersFreely = free
        assist.tracksTargets = free
        let stick = PlayerStick(tilt: [1, 0])
        let heading = MoveHeading(yaw: start.yaw + .pi / 2, stick: .forward(strength: 1))
        scene.key(.aim, down: true)
        for tick in 0..<120 {
            let moves = tick >= 60
            scene.tick(
                CombatStep(vCount: 312), player: &player, controls: [], stick: moves ? stick : .neutral,
                heading: moves ? heading : nil, running: false, collision: collision, assist: assist)
        }
        return (
            simd_distance(player.groundPosition, start.groundPosition), (player.yaw - start.yaw).wrapped, scene.phase
        )
    }

    let original = walk(free: false), free = walk(free: true)
    #expect(original.distance < 0.05 && original.phase == .aiming)
    #expect(free.distance > 0.6 && abs(free.turn - .pi / 2) < 0.05 && free.phase == .aiming)
}

@Test(.needsDisc, arguments: [SIMD2<Float>(0, -1), [-0.5, -0.8]])
func pullingBackWalksHarryBackward(tilt: SIMD2<Float>) throws {
    var street = try Street(free: true)
    let start = try street.player
    street.run(60, tilt)
    let end = try street.player, travel = end.groundPosition - start.groundPosition
    #expect(end.action == .back && simd_length(travel) > 0.8)
    #expect(abs((end.yaw - start.yaw).wrapped) < .pi / 4)

    // A sideways direction leads him there again.
    let view = street.world.camera.yaw
    street.run(40, [1, 0])
    #expect(try street.player.action == .walk)
    #expect(abs((try street.player.yaw - view - .pi / 2).wrapped) < 0.1)
}

@Test(.needsDisc) func pullingBackAtARunTurnsHarryAround() throws {
    var street = try Street(free: true)
    let start = try street.player.yaw
    street.run(40, [0, -1], running: true)
    #expect(try street.player.action == .run)
    #expect(abs((try street.player.yaw - start).wrapped) > 2.9)
}

@Test(.needsDisc) func storyStreetAlsoBacksUp() throws {
    var world = World(map: try TestDisc.library().map(.town))
    world.movement = .cameraRelative
    world.assist.steersFreely = true
    for tilt in [SIMD2<Float>(0, 1), [0, -1]] {
        for _ in 0..<40 {
            world.advance(seconds: 1 / 60, controls: [], stick: PlayerStick(tilt: tilt), running: false)
        }
        #expect(world.visiblePlayer?.action == (tilt.y > 0 ? .walk : .back))
    }
}

/// The first Groaner runs past Harry while he backs up. "Back" keeps leading away from it.
@Test(.needsDisc) func lockedRetreatNeverWalksAtTheEnemy() throws {
    var street = try Street(free: true)
    street.world.combatKey(.aim, down: true)
    street.run(60)
    var passed = false
    let front = try street.player.yaw
    // Later the second Groaner reaches him.
    for _ in 0..<160 {
        street.run(1, [0, -1])
        let player = try street.player
        passed = passed || abs((player.yaw - front).wrapped) > .pi / 2
        #expect(street.world.combat?.isTargetLocked == true)
        #expect(player.action == .back || player.action == .idle)
    }
    #expect(passed)
    #expect(try street.player.action == .back)
}

@Test func retreatEndsAwayFromTheBottomOfTheScreen() {
    var retreat = Retreat()
    func step(_ degrees: Float, facing: Float = 0, locked: Bool = false) -> MoveHeading {
        let angle = degrees * .pi / 180
        return retreat.update(
            MoveHeading(yaw: angle, stick: .neutral), direction: angle, facing: facing, locked: locked)
    }

    #expect(!step(120).backsUp && step(140).backsUp && step(120).backsUp && !step(100).backsUp)
    // Harry already faces the camera, so he just walks on.
    #expect(!step(180, facing: .pi).backsUp)
    #expect(step(180).backsUp && step(180, facing: .pi, locked: true).facing.wrapped.magnitude > 3.1)
    #expect(!step(180, facing: .pi).backsUp)
}
