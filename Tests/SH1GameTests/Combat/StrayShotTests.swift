import SHCore
import SH1Assets
import Testing
import simd
@testable import SH1Game

/// Every bullet that reaches no enemy is recorded once, up to the end of its range.
@Test func strayShotsFollowTheMissedBullets() throws {
    for (weapon, pellets, range) in [(Weapon.handgun, 1, Float(12)), (.shotgun, 12, 12), (.rifle, 1, 15)] {
        var range25 = RangeFixture(distance: 25)
        range25.tap(.select(weapon))
        range25.tap(.attack)
        range25.advance(120)

        let shots = range25.scene.strayShots.shots
        #expect(shots.map(\.serial) == Array(0..<pellets), "\(weapon)")
        #expect(shots.allSatisfy { $0.weapon == weapon && abs(simd_length($0.delta) - range) < 0.05 })
        #expect(shots.allSatisfy { $0.time > 0 && $0.time < range25.scene.strayShots.clock })
    }
}

/// A pipe has no bullet, and the laser of the Hyper Blaster chips nothing.
@Test func strayShotsNeedABullet() {
    for weapon in [Weapon.pipe, .blaster] {
        var range25 = RangeFixture(distance: 25)
        range25.tap(.select(weapon))
        range25.tap(.attack)
        range25.advance(160)
        #expect(range25.scene.strayShots.shots.isEmpty, "\(weapon)")
    }
}

/// Pellets either hit or miss, and reporting the misses draws nothing from the combat's generator.
@Test func strayPelletsLeaveTheRandomOrderAlone() {
    let body = BodyVolume(center: [0, 0.5, -8], bottom: 0, top: 1, radius: 0.4)
    let trace = CombatTrace(bodies: [body], collision: RangeFixture(distance: 6).collision)
    let ray = GunRay(origin: [0, 0.5, 0], yaw: 0, pitch: 1024)
    var silent = CombatRandom(seed: 1514), reporting = CombatRandom(seed: 1514)
    var misses = 0

    let expected = silent.fire(weapon: .shotgun, ray: ray, aimTime: 0, target: nil, trace: trace)
    let hits = reporting.fire(
        weapon: .shotgun, ray: ray, aimTime: 0, target: nil, trace: trace, onMiss: { _ in misses += 1 })
    #expect(misses > 0 && hits.count + misses == GunAttack.shotgun.pellets)
    #expect(hits.map(\.damage) == expected.map(\.damage))
    #expect(reporting.seed == silent.seed)
}
