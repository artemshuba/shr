import Foundation
import SHCore
import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private extension RangeFixture {
    /// The angle between Harry's facing and an enemy, in degrees.
    func error(to slot: Int) -> Float {
        let direction = scene.dogs[slot].point - player.groundPosition
        return abs((direction.yaw - player.yaw).wrapped) * 180 / .pi
    }

    mutating func hold(_ ticks: Int, controls: Set<Control> = [], heading: MoveHeading? = nil) {
        var assist = ControlAssist()
        assist.tracksTargets = true
        for _ in 0..<ticks {
            scene.clearSounds()
            scene.tick(
                time.next(), player: &player, controls: controls, heading: heading, running: false,
                collision: collision, assist: assist)
        }
    }
}

@Test func modernLockTurnsToAnEnemyBehindHarry() {
    var range = RangeFixture(distance: 5)
    range.player.faceInCombat(0)
    #expect(range.error(to: 0) > 170)
    range.scene.key(.aim, down: true)

    var original = range
    original.advance(60)
    #expect(original.scene.target == nil && original.error(to: 0) > 150)

    range.hold(120)
    #expect(range.scene.target == 0 && range.scene.isTargetLocked)
    #expect(range.error(to: 0) < 5)

    range.scene.key(.aim, down: false)
    range.hold(60)
    #expect(!range.scene.isTargetLocked && range.scene.target == nil)
}

@Test func modernLockSwitchesSidesAndFiresAtTheNewTarget() {
    // Harry faces +Z here, so an enemy at a smaller X stands to his right.
    var range = RangeFixture(distance: 5, health: 1000, second: [-8.5, -146])
    range.scene.key(.aim, down: true)
    range.hold(60)
    #expect(range.scene.target == 0)

    // Nobody stands on the other side.
    range.scene.switchTarget(to: -1)
    range.hold(60)
    #expect(range.scene.target == 0)

    range.scene.switchTarget(to: 1)
    range.hold(60)
    #expect(range.scene.target == 1 && range.error(to: 1) < 5)

    let health = range.scene.dogs.map(\.healthQ12)
    range.scene.key(.attack, down: true)
    range.hold(60)
    range.scene.key(.attack, down: false)
    #expect(range.scene.dogs[0].healthQ12 == health[0] && range.scene.dogs[1].healthQ12 < health[1])

    // A second flick during the turn goes back without waiting for it.
    range.hold(120)
    range.scene.switchTarget(to: -1)
    range.hold(6)
    range.scene.switchTarget(to: 1)
    range.hold(90)
    #expect(range.scene.target == 1 && range.scene.phase == .aiming)
}

@Test func modernLockMovesOnWhenItsEnemyDies() {
    var range = RangeFixture(distance: 5, health: 100, second: [-8.5, -146])
    range.scene.key(.aim, down: true)
    range.hold(60)
    #expect(range.scene.target == 0)

    range.scene.key(.attack, down: true)
    for _ in 0..<600 where range.scene.dogs[0].healthQ12 > 0 { range.hold(1) }
    range.scene.key(.attack, down: false)
    #expect(range.scene.dogs[0].healthQ12 <= 0)
    range.hold(120)
    #expect(range.scene.target == 1 && range.error(to: 1) < 5)
}

@Test(.needsDisc) func modernLockStrafesWithoutLosingTheEnemy() throws {
    let disc = try TestDisc.library()
    let map = try disc.map(.opening, loadStory: false), assets = try CombatAssets(disc)
    for movement in MovementStyle.allCases {
        var world = World(map: map, combatAssets: assets)
        world.movement = movement
        world.assist.tracksTargets = true
        world.combatKey(.aim, down: true)
        func run(_ ticks: Int, _ tilt: SIMD2<Float> = .zero) {
            for _ in 0..<ticks {
                world.advance(seconds: 1 / 60, controls: [], stick: PlayerStick(tilt: tilt), running: true)
            }
        }

        run(45)
        let start = try #require(world.visiblePlayer).groundPosition
        run(60, [-1, 0])
        let player = try #require(world.visiblePlayer)
        let combat = try #require(world.combat)
        let slot = try #require(combat.target)
        let error = ((combat.enemies[slot].point - player.groundPosition).yaw - player.yaw).wrapped
        #expect(combat.isTargetLocked && combat.phase == .aiming)
        #expect(player.action == .stepLeft && simd_distance(player.groundPosition, start) > 0.4)
        #expect(abs(error) < 0.1)
    }
}

@Test func modernMeleeFacesTheLockedEnemy() {
    var range = RangeFixture(distance: 4, health: 1000)
    range.player.faceInCombat(1024)
    range.scene.key(.select(.pipe), down: true)
    range.scene.key(.aim, down: true)
    range.hold(120)
    #expect(range.scene.weapon == .pipe && range.scene.isTargetLocked && range.error(to: 0) < 5)
}

@Test func modernLockSurvivesEveryWeapon() {
    for weapon in Weapon.allCases {
        var range = RangeFixture(distance: 5, health: 5000, second: [-8.5, -146])
        range.scene.key(.select(weapon), down: true)
        range.scene.key(.aim, down: true)
        range.scene.key(.attack, down: true)
        for step in 0..<20 {
            range.scene.switchTarget(to: step.isMultiple(of: 2) ? 1 : -1)
            range.hold(37, controls: step.isMultiple(of: 3) ? [.right] : [.forward])
        }
        #expect(range.scene.weapon == weapon)
    }
}

@Test func lockedStepsKeepHarryFacingHisEnemy() {
    func steps(_ heading: Float, facing: Float = 0) -> LockedSteps {
        LockedSteps(
            [.forward], stick: .neutral, heading: MoveHeading(yaw: heading, stick: .forward(strength: 1)),
            facing: facing)
    }
    #expect(steps(0.2).controls == [.forward])
    #expect(steps(.pi / 2).controls == [.stepRight] && steps(-.pi / 2).controls == [.stepLeft])
    #expect(steps(.pi).controls == [.backward] && steps(.pi).stick.y == 127)
    #expect(steps(.pi, facing: .pi).controls == [.forward])

    let own = LockedSteps([.left], stick: .neutral, heading: nil, facing: 1)
    #expect(own.controls == [.stepLeft])
    let shoulder = LockedSteps([.right, .stepLeft], stick: .neutral, heading: nil, facing: 1)
    #expect(shoulder.controls == [.stepLeft])
}

@Test func flickStepsOnceUntilTheStickReturns() {
    var flick = StickFlick()
    let travel: [Float] = [0.2, 0.5, 0.8, 1, 0.5, 0.9, 0.1, -0.7, 0]
    #expect(travel.map { flick.update([$0, 0]) } == [nil, nil, 1, nil, nil, nil, nil, -1, nil])
    #expect(flick.update([0.7, 0.9]) == nil)
}
