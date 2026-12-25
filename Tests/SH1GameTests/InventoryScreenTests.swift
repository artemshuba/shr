import SH1Assets
import Testing
@testable import SH1Game

/// The inventory without a world around it.
private struct OpenInventory {
    /// Longer than any step after a press: a frame takes 8 pictures, and a thing that vanishes 9.
    private static let settling = 24

    var screen: InventoryScreen
    var effects = [MenuEffect]()
    private var pad = MenuPad()
    private var random = CombatRandom()

    init(_ counts: [StoryItem: Int], equipped: StoryItem? = nil, health: Int = 50, wanted: Set<StoryItem> = []) {
        screen = InventoryScreen(
            Inventory(counts, equipped: equipped, map: "MAP1_S00"), selected: 0, health: health * 4096, healing: 0,
            isFlashlightOn: true, isRadioOn: true, context: InventoryContext(hasPaperMap: true, wantedItems: wanted))
        settle()
    }

    mutating func press(_ buttons: MenuButton...) {
        effects = []
        for button in buttons {
            tick([button])
            settle()
        }
    }

    mutating func reopen(from exit: InventoryScreen.Exit) {
        screen.reopen(from: exit)
        settle()
    }

    mutating func select(_ item: StoryItem) {
        for _ in 0..<screen.inventory.slotCount where screen.item(at: screen.selected) != item { press(.right) }
    }

    /// - Parameter blackScreen: What the fade of the menu has come to.
    mutating func tick(_ buttons: Set<MenuButton> = [], on blackScreen: BlackScreen = .clear) {
        pad.update(buttons)
        screen.tick(pad, screen: blackScreen, random: &random)
        effects += screen.effects
    }

    private mutating func settle() {
        for _ in 0..<Self.settling { tick() }
    }
}

@Test func medicineHealsAndRunsOut() {
    var menu = OpenInventory([.healthDrink: 2, .firstAidKit: 1], health: 50)
    #expect(menu.screen.commands?.command == .heal && menu.screen.commands?.line == nil)
    menu.press(.enter)
    #expect(menu.screen.selection == .itemCommand && menu.screen.commands?.line == 0)

    menu.press(.enter)
    #expect(menu.screen.health == 90 * 4096 && menu.screen.count(of: .healthDrink) == 1)
    #expect(menu.effects.contains(.sound(.medicine, balance: -64)) && menu.screen.selection == .item)

    menu.press(.enter, .enter)
    #expect(menu.screen.health == 100 * 4096)
    #expect(menu.screen.inventory.counts == [.firstAidKit: 1] && menu.screen.item(at: 0) == nil)
}

@Test func roundsMoveIntoTheGun() {
    var menu = OpenInventory([.handgun: 3, .handgunBullets: 14], equipped: .handgun)
    menu.press(.enter, .down)
    #expect(menu.screen.commands == .init(command: .unequipOrReload, line: 1))

    menu.press(.enter)
    #expect(menu.screen.inventory.counts == [.handgun: 15, .handgunBullets: 2])

    // The last rounds leave the ring.
    menu = OpenInventory([.handgun: 3, .handgunBullets: 5])
    menu.select(.handgunBullets)
    menu.press(.enter, .enter)
    #expect(menu.screen.inventory.counts == [.handgun: 8])
}

@Test func weaponsChangeHands() {
    var menu = OpenInventory([.handgun: 0, .knife: 1], equipped: .handgun)
    // An empty gun stays with Harry.
    #expect(menu.screen.count(of: .handgun) == 0 && menu.screen.item(at: 0) == .handgun)
    menu.select(.knife)
    menu.press(.enter, .enter)
    #expect(menu.screen.inventory.equipped == .knife)

    menu.press(.up, .enter, .enter)
    #expect(menu.screen.inventory.equipped == nil)
}

@Test func onlyWantedThingsAreUsed() {
    var menu = OpenInventory([.houseKey: 1, .gordonKey: 1], wanted: [.houseKey])
    menu.select(.gordonKey)
    menu.press(.enter, .enter)
    #expect(menu.screen.usedItem == nil && menu.screen.exit == nil)
    #expect(menu.effects.contains(.sound(.error, balance: 64)))

    // The command stays open.
    #expect(menu.screen.selection == .itemCommand)
    menu.press(.cancel)
    menu.select(.houseKey)
    menu.press(.enter, .enter)
    #expect(menu.screen.usedItem == .houseKey && menu.screen.exit == .game)
    #expect(menu.effects.last == .fade(.covers))

    menu.effects = []
    menu.tick(on: .black)
    #expect(menu.effects == [.leave])
}

@Test func thingsAreSwitchedOnAndOff() {
    var menu = OpenInventory([.flashlight: 1, .radio: 1])
    menu.press(.enter, .down, .enter)
    #expect(!menu.screen.isFlashlightOn && menu.screen.isRadioOn)

    menu.select(.radio)
    menu.press(.enter, .down, .enter)
    #expect(!menu.screen.isRadioOn)
}

@Test func placesAroundTheRing() {
    var menu = OpenInventory([.radio: 1])
    // Nothing is in his hand.
    menu.press(.up)
    #expect(menu.screen.selection == .item)
    menu.press(.down)
    #expect(menu.screen.selection == .exit)
    menu.press(.right)
    #expect(menu.screen.selection == .map)
    menu.press(.enter)
    #expect(menu.screen.exit == .map)

    menu.reopen(from: .map)
    menu.press(.left, .left)
    #expect(menu.screen.selection == .options)
    menu.press(.enter)
    #expect(menu.screen.exit == .options)

    // The button that opens the inventory closes it from any place.
    menu.reopen(from: .options)
    menu.press(.inventory)
    #expect(menu.screen.exit == .game)
}

@Test func heldButtonsRepeat() {
    var pad = MenuPad(), pulses = [Int]()
    for picture in 0..<40 {
        pad.update([.down])
        if pad.pulsed.contains(.down) { pulses.append(picture) }
        #expect(pad.hasClicked(.down) == (picture == 0))
    }
    #expect(pulses == [0, 30, 33, 36, 39])
}
