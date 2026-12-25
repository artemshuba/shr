import SH1Assets

/// What Harry can do with a thing of his inventory: `e_InvCmdId`.
package enum InventoryCommand: Sendable {
    /// Medicine.
    case heal
    case use, equip, unequip, equipOrReload, unequipOrReload
    case switchOnOrOff
    case reload, look, useOrLook
    /// The thing answers with an error.
    case none
    /// An empty slot.
    case empty

    /// Inventory_ItemUse has these for the things with a picture of their own.
    private static let readable: Set<StoryItem> = [.noteToSchool, .noteDoghouse, .receipt]
    private static let inspectable: Set<StoryItem> = [
        .keyOfLion, .keyOfWoodman, .keyOfScarecrow, .classroomKey, .gordonKey, .antiqueShopKey, .keyOfOphiel,
        .keyOfHagith, .keyOfPhaleg, .keyOfBethor, .keyOfAratron, .kaufmannKey,
    ]

    /// How many lines the command box has for it.
    var choices: Int {
        switch self {
        case .heal, .use, .equip, .unequip, .reload, .look: 1
        case .equipOrReload, .unequipOrReload, .switchOnOrOff, .useOrLook: 2
        case .none, .empty: 0
        }
    }

    /// Inventory_ItemCommandSet
    ///
    /// - Parameters:
    ///   - item: Nil for an empty slot.
    ///   - equipped: What Harry has in his hands.
    ///   - silencesRadio: Whether the radio does not answer on this map.
    init(for item: StoryItem?, equipped: StoryItem?, silencesRadio: Bool) {
        guard let item else {
            self = .empty
            return
        }

        self =
            switch item.group {
            case .medicine: .heal
            case .melee: item == equipped ? .unequip : .equip
            case .gun where item == .hyperBlaster: item == equipped ? .unequip : .equip
            case .gun: item == equipped ? .unequipOrReload : .equipOrReload
            case .ammunition: .reload
            case .thing: Self.command(for: item, silencesRadio: silencesRadio)
            }
    }

    private static func command(for item: StoryItem, silencesRadio: Bool) -> Self {
        switch item {
        case .flashlight: .switchOnOrOff
        case .radio: silencesRadio ? .none : .switchOnOrOff
        case .flauros: .none
        case _ where readable.contains(item): .look
        case _ where inspectable.contains(item): .useOrLook
        default: .use
        }
    }
}
