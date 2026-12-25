import SH1Assets

/// `Savegame.items` while a menu shows them.
struct Inventory: Sendable {
    /// INV_ITEM_COUNT_MAX, and the smallest `invSlotCount`.
    private static let mostSlots = 40, fewestSlots = 8
    /// The maps where the radio does not answer to its switch.
    private static let quietMaps: Set<String> = ["MAP5_S00", "MAP6_S03"]
    /// D_80025EB0: the order of the things by their numbers. The first one in it stands first.
    private static let order: [StoryItem] = [
        .healthDrink, .firstAidKit, .ampoule, .handgun, .handgunBullets, .shotgun, .shotgunShells, .rifle,
        .rifleShells, .hyperBlaster, .knife, .pipe, .hammer, .axe, .chainsaw, .drill, .katana, .flashlight, .radio,
        .gasoline, .noteToSchool, .noteDoghouse, .houseKey, .keyOfLion, .keyOfWoodman, .keyOfScarecrow, .chemical,
        .goldMedallion, .silverMedallion, .rubberBall, .pictureCard, .classroomKey, .libraryReserveKey, .gordonKey,
        .flauros, .drawbridgeKey, .plasticBottle, .unknownLiquid, .basementKey, .basementStoreroomKey,
        .examinationRoomKey, .bloodPack, .disinfectingAlcohol, .lighter, .videoTape, .plateOfQueen, .plateOfHatter,
        .plateOfTurtle, .plateOfCat, .antiqueShopKey, .sewerKey, .sewerExitKey, .kaufmannKey, .receipt, .safeKey,
        .magnet, .motorcycleKey, .birdCageKey, .pliers, .screwdriver, .camera, .ringOfContract, .stoneOfTime,
        .keyOfOphiel, .keyOfHagith, .keyOfPhaleg, .keyOfBethor, .keyOfAratron, .amuletOfSolomon, .crestOfMercury,
        .ankh, .daggerOfMelchior, .diskOfOuroboros, .channelingStone, .lobbyKey,
    ]

    private(set) var slots: [InventorySlot]
    /// `invSlotCount`: how many places the ring has. Free ones fill it up.
    let slotCount: Int
    /// `equippedWeapon`
    private(set) var equipped: StoryItem?
    /// `weaponInventoryIdx`
    private(set) var equippedSlot: Int?
    private let silencesRadio: Bool

    /// func_8004F190, which sorts the things before a menu shows them.
    init(_ counts: [StoryItem: Int], equipped: StoryItem?, map: String) {
        let places = Dictionary(uniqueKeysWithValues: Self.order.enumerated().map { ($1, $0) })
        let items = counts.filter { $1 > 0 || $0.group == .gun }.sorted {
            let first = places[$0.key] ?? -1, second = places[$1.key] ?? -1
            return first == second ? $0.key.rawValue < $1.key.rawValue : first < second
        }
        var slots = items.prefix(Self.mostSlots).map { InventorySlot(item: $0.key, count: $0.value) }
        slotCount = max(Self.fewestSlots, slots.count)
        slots += [InventorySlot](repeating: .empty, count: slotCount - slots.count)
        self.slots = slots
        self.equipped = equipped
        equippedSlot = equipped.flatMap { weapon in slots.firstIndex { $0.item == weapon } }
        silencesRadio = Self.quietMaps.contains(map)
        setCommands()
    }

    /// Everything that is left, by its number. An empty gun is there with a zero.
    var counts: [StoryItem: Int] {
        Dictionary(
            slots.compactMap { slot in slot.item.map { ($0, slot.count) } }.filter { $0.1 > 0 || $0.0.group == .gun },
            uniquingKeysWith: { first, _ in first })
    }

    func slot(of item: StoryItem?) -> Int? {
        guard let item else { return nil }

        return slots.firstIndex { $0.item == item }
    }

    mutating func equip(_ slot: Int) {
        equipped = slots[slot].item
        equippedSlot = slot
        setCommands()
    }

    mutating func unequip() {
        equipped = nil
        equippedSlot = nil
        setCommands()
    }

    mutating func setCount(_ count: Int, at slot: Int) { slots[slot].count = count }

    /// The place stays empty until the menu closes.
    mutating func clear(_ slot: Int) {
        slots[slot].item = nil
        setCommands()
    }

    /// Items_AmmoReloadCompute: moves as many rounds as the gun still takes.
    mutating func load(gun: Int, from rounds: Int) {
        guard let weapon = slots[gun].item?.weapon else { return }

        let amount = min(weapon.capacity - slots[gun].count, slots[rounds].count)
        slots[gun].count += amount
        slots[rounds].count -= amount
    }

    /// Whether a gun still takes more rounds than there are.
    func runsOut(_ rounds: Int, for gun: Int) -> Bool {
        guard let weapon = slots[gun].item?.weapon else { return false }

        return slots[rounds].count < weapon.capacity - slots[gun].count
    }

    /// Inventory_ItemCommandSet
    private mutating func setCommands() {
        for index in slots.indices {
            slots[index].command = InventoryCommand(
                for: slots[index].item, equipped: equipped, silencesRadio: silencesRadio)
        }
    }
}
