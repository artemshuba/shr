import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// What a fight adds to the results of the game: the end of Combat_AttackUpdate, and func_80037E78.
struct FightCountTests {
    /// Ticks for the aim, and for an attack until its end.
    private static let aiming = 60, attack = 100

    private static func fight(
        _ weapon: Weapon, distance: Float, health: Int = 5000, attacks: Int = 1,
        setUp: (inout CombatScene) -> Void = { _ in }
    ) -> FightCount {
        var arena = RangeFixture(distance: distance, health: health)
        setUp(&arena.scene)
        arena.tap(.select(weapon))
        arena.scene.key(.aim, down: true)
        arena.advance(aiming)
        for _ in 0..<attacks {
            arena.tap(.attack)
            arena.advance(attack)
        }
        return arena.scene.takeCount()
    }

    /// The handgun reaches 12 metres, and its middle range ends after a third of them.
    @Test func shotsCountByDistance() {
        #expect(Self.fight(.handgun, distance: 1.5) == FightCount(shots: 1, close: 1))
        #expect(Self.fight(.handgun, distance: 3.5) == FightCount(shots: 1, middle: 1))
        #expect(Self.fight(.handgun, distance: 9) == FightCount(shots: 1, long: 1))
        #expect(Self.fight(.handgun, distance: 3.5) { $0.aimRules.dark = true } == FightCount(shots: 1, dark: 1))
    }

    @Test func shotsAtNobodyAndOtherGuns() {
        #expect(Self.fight(.handgun, distance: 25) == FightCount(shots: 1))
        #expect(Self.fight(.shotgun, distance: 3.5) == FightCount(shots: 1))
        #expect(Self.fight(.blaster, distance: 25) == FightCount(shots: 1, special: 1))
    }

    @Test func emptyGunCountsNothing() {
        let count = Self.fight(.handgun, distance: 25) {
            $0.ammunition = CombatAmmunition(
                unlimited: false, inventory: [.handgun: CombatAmmunition.Count(loaded: 0, reserve: 0)])
        }
        #expect(count == FightCount())
    }

    @Test func oneDeathCountsOnce() {
        let shot = Self.fight(.handgun, distance: 1.5, health: 1, attacks: 2)
        #expect(shot.shootingKills == 1 && shot.fightingKills == 0)
        let blow = Self.fight(.pipe, distance: 1, health: 1, attacks: 2)
        #expect(blow == FightCount(shots: 0, fightingKills: 1))
    }

    /// Of the blades only those of a later game count.
    @Test func swingsOfTheSpecialBlades() {
        #expect(Self.fight(.knife, distance: 25) == FightCount())
        #expect(Self.fight(.katana, distance: 25) == FightCount(shots: 0, special: 1))
    }
}
