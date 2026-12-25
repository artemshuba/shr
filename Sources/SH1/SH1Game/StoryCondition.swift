import SH1Assets

/// How Harry comes into an encounter of the story.
struct StoryCondition: Sendable {
    /// Q12.
    var health = PlayerInjury.fullHealth
    /// The seconds in Q12 that an ampoule still heals.
    var healing = 0
    var weapons = [Weapon]()
    var weaponInHand: Weapon?
    var ammunition = Self.noAmmunition
    var isFlashlightOn = false

    /// What a game starts with.
    static let noAmmunition = CombatAmmunition(
        unlimited: false,
        inventory: Dictionary(
            uniqueKeysWithValues: Weapon.allCases.map {
                ($0, CombatAmmunition.Count(loaded: $0.hasMagazine ? 0 : $0.capacity, reserve: 0))
            }))
}
