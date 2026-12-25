import SH1Assets

/// The inventory: GameState_ItemScreens_Update for GameState_InventoryScreen. One tick is one picture of the PAL
/// original, a fiftieth of a second.
package struct InventoryScreen: Sendable {
    /// `e_InvSelectionId`
    package enum Selection: Int, Sendable {
        case item, hand, exit, options, map, itemCommand, handCommand, health, look
    }

    /// Where the player goes from here.
    enum Exit: Sendable, Equatable { case game, options, map }

    /// `gameStateSteps[1]`, whose numbers the comments name.
    enum Step: Sendable, Equatable {
        /// 1
        case browse
        /// 5 to 9 and 11
        case equip, unequip, reloadHand, reload, heal, use
        /// 12 and 16: a line says why nothing happens.
        case refuse, complain
        /// 13 to 15: the picture of a thing opens, stays and closes.
        case open, look, close
        /// 17
        case leaveWithItem
        /// 18 to 20
        case leave(Exit)
    }

    /// The commands of the thing that is selected, as this picture shows them.
    package struct CommandBox: Sendable, Equatable {
        package let command: InventoryCommand
        /// The line that is chosen. Nil while the selection is somewhere else.
        package let line: Int?
    }

    /// The pictures that a thing has in front of the camera until a press closes it, and those until it is there.
    static let lookLength = 0x40, openingLength = 0x20

    var inventory: Inventory
    var context: InventoryContext
    /// Q12.
    package internal(set) var health: Int
    /// The seconds in Q12 that an ampoule still heals.
    var healing: Int
    package internal(set) var isFlashlightOn: Bool
    package internal(set) var isRadioOn: Bool
    /// `invItemSelectedIdx`
    var selected: Int
    package var selection = Selection.item
    var oldSelection = Selection.item
    /// `g_Inventory_CmdSelectedIdx`
    var line = 0
    /// Pictures since the selection has changed.
    var frameTime = 0
    var step = Step.browse
    /// `g_Inventory_ScrollTransitionTimer` as far as the steps count with it.
    var time = 0
    /// The slot of the rounds that a gun takes.
    var rounds: Int?
    /// Whether the selection still moves with a button that stays down.
    var isScrolling = true
    /// How far a picture has opened or closed.
    package internal(set) var lookTime = 0
    /// What Harry has used here.
    private(set) var usedItem: StoryItem?
    /// What the last tick asked for.
    private(set) var effects = [MenuEffect]()

    package internal(set) var ring: ItemRing
    package private(set) var frames = SelectionFrames(.item)
    package private(set) var scan = HealthScan()
    package internal(set) var note = ItemNote()
    package private(set) var commands: CommandBox?
    /// Pictures since the menu has opened, for all that blinks.
    package private(set) var frame = 0

    init(
        _ inventory: Inventory, selected: Int, health: Int, healing: Int, isFlashlightOn: Bool, isRadioOn: Bool,
        context: InventoryContext
    ) {
        self.inventory = inventory
        self.selected = min(selected, inventory.slotCount - 1)
        self.health = health
        self.healing = healing
        self.isFlashlightOn = isFlashlightOn
        self.isRadioOn = isRadioOn
        self.context = context
        ring = ItemRing(
            selection: self.selected, equipped: inventory.equippedSlot, slotCount: inventory.slotCount)
    }

    /// The menu is over once the picture is black.
    var exit: Exit? {
        if case .leave(let exit) = step { exit } else { nil }
    }

    /// Back from another screen, with everything as it was.
    mutating func reopen(from exit: Exit) {
        selection = exit == .options ? .options : .map
        oldSelection = selection
        isScrolling = false
        frameTime = 0
        line = 0
        lookTime = 0
        time = 0
        step = .browse
        usedItem = nil
        scan = HealthScan()
        note.rewind()
        ring = ItemRing(selection: selected, equipped: inventory.equippedSlot, slotCount: inventory.slotCount)
    }

    mutating func tick(_ pad: MenuPad, screen: BlackScreen, random: inout CombatRandom) {
        effects = []
        commands = nil
        frame += 1
        switch step {
        case .browse, .equip, .unequip, .reloadHand, .reload, .heal, .use, .refuse, .complain, .open:
            if selected == ring.center && screen.isClear { answer(pad) }
            showCommands()
            explain()
        case .leaveWithItem:
            effects.append(.fade(.covers))
            step = .leave(.game)
        case .leave where screen.isBlack:
            effects.append(.leave)
            return
        case .leave, .look, .close: break
        }

        moveItems(pad)
        let item = noteSlot.flatMap { inventory.slots[$0].item }
        note.tick(
            item, isShown: ![.exit, .options, .map].contains(selection),
            lengths: item.flatMap { context.letters[$0] } ?? (0, 0))
        scan.tick(health: health, random: &random)
        frames.tick(from: oldSelection, to: selection, time: frameTime)
    }

    /// The step after a press lasts for one picture.
    private mutating func explain() {
        switch step {
        case .refuse: note.refuse()
        case .complain: note.complainOfDarkness()
        default: return
        }

        step = .browse
    }

    /// Gfx_Inventory_CmdOptionsDraw
    private mutating func showCommands() {
        let isInHand = selection == .hand || selection == .handCommand
        guard let slot = isInHand ? inventory.equippedSlot : selected else { return }

        let place = inventory.slots[slot]
        guard !(place.item == .flashlight && context.ignoresFlashlight) else { return }

        let isChosen = selection == .itemCommand || selection == .handCommand
        commands = CommandBox(command: place.command, line: isChosen ? line : nil)
    }

    /// The thing that the words are about.
    private var noteSlot: Int? {
        switch selection {
        case .item, .itemCommand, .health, .look: selected
        case .hand, .exit, .options, .map, .handCommand: inventory.equippedSlot
        }
    }

    mutating func ask(_ effect: MenuEffect) { effects.append(effect) }

    /// Inventory_ItemUse
    mutating func use(_ slot: Int) {
        guard let item = inventory.slots[slot].item, context.wantedItems.contains(item) else {
            step = .refuse
            return
        }

        frameTime = 1
        selection = .item
        step = .use
        // Game_TurnFlashlightOn
        isFlashlightOn = true
        usedItem = item
    }
}

// MARK: - For the picture

extension InventoryScreen {
    package var isRadioListed: Bool { inventory.slot(of: .radio) != nil }
    package var difficulty: CombatDifficulty { context.difficulty }
    /// Whether the frames blink around what is selected.
    package var isSettled: Bool { frameTime == SelectionFrames.duration }
    /// Whether the bars behind the words show.
    package var hasBars: Bool { exit != .game }
    package var isClosingLook: Bool { step == .close }
    /// The rounds in the gun that Harry holds.
    package var roundsInHand: Int? {
        guard let slot = inventory.equippedSlot, let item = inventory.slots[slot].item, item.group == .gun,
            item != .hyperBlaster
        else { return nil }

        return inventory.slots[slot].count
    }
    /// The thing whose picture opens.
    package var lookedAt: StoryItem? {
        guard selection == .look || step == .close else { return nil }

        return inventory.slots[selected].item
    }
    /// The line under the paper map.
    package var mapNote: MapNote? {
        guard selection == .map, commands != nil else { return nil }

        return !context.hasPaperMap ? .missing : context.isLit ? nil : .tooDark
    }

    package enum MapNote: Sendable { case tooDark, missing }

    package func item(at slot: Int) -> StoryItem? { inventory.slots[slot].item }

    /// How many of a thing there are.
    package func count(of item: StoryItem) -> Int {
        inventory.slot(of: item).map { inventory.slots[$0].count } ?? 0
    }
}
