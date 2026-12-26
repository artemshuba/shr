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

    /// By `e_InvItemId`.
    private(set) var counts = [StoryItem: Int]()
    /// By `e_PaperMapIdx`.
    private(set) var paperMaps = Set<Int>()
    /// The paper map of the place where Harry is, `paperMapIdx`.
    var paperMap = PaperMap.oldTown.rawValue
    /// ItemToggleFlag_RadioOn
    var isRadioOn = false
    /// The thing that the inventory opens with.
    var selectedSlot = 0

    init() {}

    /// - Parameters:
    ///   - items: How many of each thing Harry has, with his weapons or without them.
    ///   - paperMaps: The maps that he has, by `e_PaperMapIdx`, and the one of the place where he is.
    init(_ items: [StoryItem: Int], paperMaps: some Sequence<Int>, paperMap: Int) {
        self.paperMap = paperMap
        replace(with: items)
        paperMaps.forEach { takePaperMap($0) }
    }

    var healthDrinks: Int { counts[.healthDrink] ?? 0 }
    var hasFlashlight: Bool { has(.flashlight) }
    var hasRadio: Bool { has(.radio) }
    var hasPaperMap: Bool { paperMaps.contains(paperMap) }
    var hasTownMap: Bool { paperMaps.contains(PaperMap.oldTown.rawValue) }

    func has(_ item: StoryItem) -> Bool { counts[item, default: 0] > 0 }

    /// A weapon goes to the encounter, which has its rounds as well.
    mutating func take(_ item: StoryItem, count: Int = 1) {
        guard item.weapon == nil, item.ammunition == nil else { return }

        if item == .radio { isRadioOn = true }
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

    /// What the inventory leaves. The weapons and their rounds go back to the encounter.
    mutating func replace(with counts: [StoryItem: Int]) {
        self.counts = counts.filter { $0.key.weapon == nil && $0.key.ammunition == nil && $0.value > 0 }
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
