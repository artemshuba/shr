import SH1Assets

/// How Harry comes into an encounter of the story.
struct StoryCondition: Sendable {
    /// What a game starts with.
    static let noAmmunition = CombatAmmunition(
        unlimited: false,
        inventory: Dictionary(
            uniqueKeysWithValues: Weapon.allCases.map {
                ($0, CombatAmmunition.Count(loaded: $0.hasMagazine ? 0 : $0.capacity, reserve: 0))
            }))

    /// Q12.
    var health = PlayerInjury.fullHealth
    /// The seconds in Q12 that an ampoule still heals.
    var healing = 0
    var weapons = [Weapon]()
    var weaponInHand: Weapon?
    var ammunition = Self.noAmmunition
    var isFlashlightOn = false
}

// In an extension, so that the initializer with all members stays.
extension StoryCondition {
    /// - Parameters:
    ///   - items: How many of each thing Harry has. An empty gun is there with a zero.
    ///   - weapon: The one in his hand.
    init(_ items: [StoryItem: Int], weapon: StoryItem?, health: Int) {
        self.health = health
        weapons = Weapon.allCases.filter { StoryItem($0).map { items[$0] != nil } == true }
        weaponInHand = weapon?.weapon
        ammunition.keep(items)
    }
}
