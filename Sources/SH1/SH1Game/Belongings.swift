import SH1Assets

/// What Harry carries besides his weapons and their ammunition, which belong to the encounter.
struct Belongings: Sendable {
    /// HANDGUN_AMMO_PICKUP_ITEM_COUNT, the rounds in Cybil's pistol.
    static let pistolRounds = 15
    /// Taking one paper map brings those of the other floors, and those of the other world: Event_PaperMapTake.
    private static let companions: [PaperMap: [PaperMap]] = [
        .centralTown: [.otherCentralTown],
        .schoolGround: [
            .schoolBasement, .schoolUpper, .schoolRoof, .otherSchoolBasement, .otherSchoolGround, .otherSchoolUpper,
            .otherSchoolRoof,
        ],
        .sewer: [.lowerSewer],
        .hospitalBasement: [.otherHospitalBasement],
        .hospitalGround: [
            .hospitalSecond, .hospitalThird, .otherHospitalGround, .otherHospitalSecond, .otherHospitalThird,
        ],
    ]
    /// func_8004F190 joins the medicine up to this, and drops the second one of everything else.
    private static let limit = 100

    /// `e_PaperMapIdx`
    private enum PaperMap: Int {
        case otherPlaces, oldTown, centralTown, otherCentralTown, resortTown
        case schoolBasement, schoolGround, schoolUpper, schoolRoof
        case otherSchoolBasement, otherSchoolGround, otherSchoolUpper, otherSchoolRoof
        case sewer, lowerSewer, otherSewer
        case hospitalBasement, hospitalGround, hospitalSecond, hospitalThird
        case otherHospitalBasement, otherHospitalGround, otherHospitalSecond, otherHospitalThird
    }

    /// By `e_InvItemId`.
    private(set) var counts = [StoryItem: Int]()
    /// By `e_PaperMapIdx`.
    private(set) var paperMaps = Set<Int>()

    var healthDrinks: Int { counts[.healthDrink] ?? 0 }
    var hasFlashlight: Bool { has(.flashlight) }
    var hasRadio: Bool { has(.radio) }
    var hasTownMap: Bool { paperMaps.contains(PaperMap.oldTown.rawValue) }

    func has(_ item: StoryItem) -> Bool { counts[item, default: 0] > 0 }

    /// A weapon goes to the encounter, which has its rounds as well.
    mutating func take(_ item: StoryItem, count: Int = 1) {
        guard item.weapon == nil, item.ammunition == nil else { return }

        let isMedicine = [StoryItem.healthDrink, .firstAidKit, .ampoule].contains(item)
        guard let owned = counts[item] else {
            counts[item] = count
            return
        }

        if isMedicine { counts[item] = min(Self.limit, owned + count) }
    }

    /// `Savegame.items` with the weapons and their rounds, as the functions of a map see it: how many of each thing
    /// there are, by its number. An empty gun is there with a zero.
    func inventory(with condition: StoryCondition) -> [Int: Int] {
        var inventory = Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) })
        for weapon in condition.weapons {
            guard let item = StoryItem(weapon) else { continue }

            inventory[item.rawValue] = weapon.hasMagazine ? condition.ammunition[weapon].loaded : 1
        }
        for weapon in Weapon.allCases where condition.ammunition[weapon].reserve > 0 {
            guard let item = StoryItem(roundsFor: weapon) else { continue }

            inventory[item.rawValue] = condition.ammunition[weapon].reserve
        }
        return inventory
    }

    /// Player_ItemRemove
    mutating func use(_ item: StoryItem) {
        guard let count = counts[item] else { return }

        counts[item] = count > 1 ? count - 1 : nil
    }

    mutating func takeTownMap() { takePaperMap(PaperMap.oldTown.rawValue) }

    /// - Parameter index: A value of `e_PaperMapIdx`.
    mutating func takePaperMap(_ index: Int) {
        let others = PaperMap(rawValue: index).flatMap { Self.companions[$0] } ?? []
        paperMaps.formUnion([index] + others.map(\.rawValue))
    }
}
