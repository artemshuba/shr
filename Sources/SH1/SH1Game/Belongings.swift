import SH1Assets

/// What Harry carries besides his weapons.
struct Belongings: Sendable {
    /// HANDGUN_AMMO_PICKUP_ITEM_COUNT, the rounds in Cybil's pistol.
    static let pistolRounds = 15

    private(set) var healthDrinks = 0
    private(set) var hasFlashlight = false
    private(set) var hasRadio = false
    var hasTownMap = false

    /// A weapon goes to the encounter, which has its rounds as well.
    mutating func take(_ item: StoryItem) {
        switch item {
        case .knife: break
        case .flashlight: hasFlashlight = true
        case .radio: hasRadio = true
        case .healthDrink: healthDrinks += 1
        }
    }
}
