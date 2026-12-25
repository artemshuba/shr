import SH1Assets

/// Inventory_PlayerItemScroll: what happens to the things after a command.
extension InventoryScreen {
    /// Q12 of what medicine brings, and the seconds that an ampoule goes on.
    private static let drinkHealth = 40 * 4096, kitHealth = 80 * 4096, ampouleHealth = 100 * 4096
    private static let ampouleTime = 300 * 4096, fullHealth = 100 * 4096
    private static let healBalance = -64
    /// A picture closes this many times as fast as it opens.
    private static let closingSpeed = 2

    mutating func moveItems(_ pad: MenuPad) {
        switch step {
        case .browse: ring.roll(to: selected)
        case .equip: equip()
        case .unequip: unequip()
        case .reloadHand: reloadHand()
        case .reload: reload()
        case .heal: heal()
        case .use: spend()
        case .open, .look, .close: moveLook(pad)
        case .refuse, .complain, .leaveWithItem, .leave: break
        }
        ring.spin(selected)
    }

    /// - Returns: Whether the step is over.
    private mutating func passTime() -> Bool {
        time += 1
        guard time == ItemRing.growthLength else { return false }

        time = 0
        step = .browse
        return true
    }

    private mutating func equip() {
        if time == 0 { ring.hold(selected) }
        guard passTime() else {
            ring.growHand(time: time)
            return
        }

        selection = .item
        inventory.equip(selected)
    }

    private mutating func unequip() {
        guard passTime() else {
            ring.shrinkHand(time: time)
            return
        }

        selection = .item
        inventory.unequip()
    }

    /// A slot with nothing left in it gets smaller until it is empty.
    private mutating func vanish(_ slot: Int) {
        if passTime() { inventory.clear(slot) } else { ring.shrink(slot, time: time) }
    }

    /// Whether the rounds beside a gun are gone. The sorted inventory always has them in the next slot.
    private func hasEmptied(after slot: Int) -> Bool {
        rounds != nil && inventory.slots.indices.contains(slot + 1) && inventory.slots[slot + 1].count == 0
    }

    private var isSelectionSpent: Bool {
        inventory.slots[selected].count == 0 && inventory.slots[selected].item?.group == .ammunition
    }

    private mutating func reloadHand() {
        guard let hand = inventory.equippedSlot else { return }

        if time == 0 {
            rounds = roundsSlot(for: hand)
            rounds.map { inventory.load(gun: hand, from: $0) }
        }
        selection = .item
        if isSelectionSpent {
            vanish(selected)
        } else if hasEmptied(after: hand) {
            vanish(hand + 1)
        } else {
            _ = passTime()
        }
    }

    private mutating func reload() {
        var isSpent = false
        if time == 0 {
            rounds = nil
            if inventory.slots[selected].item?.group == .ammunition {
                gunSlot(for: selected).map { inventory.load(gun: $0, from: selected) }
            } else if let slot = roundsSlot(for: selected) {
                rounds = slot
                // The gun gets smaller for one picture before its rounds do.
                isSpent = inventory.runsOut(slot, for: selected)
                inventory.load(gun: selected, from: slot)
            }
        }
        selection = .item
        if isSelectionSpent || isSpent {
            vanish(selected)
        } else if hasEmptied(after: selected) {
            vanish(selected + 1)
        } else {
            _ = passTime()
        }
    }

    private func roundsSlot(for gun: Int) -> Int? {
        inventory.slot(of: inventory.slots[gun].item?.weapon.flatMap { StoryItem(roundsFor: $0) })
    }

    private func gunSlot(for rounds: Int) -> Int? {
        inventory.slot(of: inventory.slots[rounds].item?.ammunition.flatMap { StoryItem($0) })
    }

    private mutating func heal() {
        if time == 0 { takeMedicine() }
        if inventory.slots[selected].count == 0 { vanish(selected) } else { _ = passTime() }
        if step == .browse { selection = .item }
    }

    private mutating func takeMedicine() {
        switch inventory.slots[selected].item {
        case .healthDrink: health += Self.drinkHealth
        case .firstAidKit: health += Self.kitHealth
        case .ampoule:
            health += Self.ampouleHealth
            healing = Self.ampouleTime
        default: return
        }

        ask(.sound(.medicine, balance: Self.healBalance))
        health = min(max(health, 0), Self.fullHealth)
        inventory.setCount(inventory.slots[selected].count - 1, at: selected)
    }

    private mutating func spend() {
        if time == 0, inventory.slots[selected].item?.isSpentByUse == true { inventory.setCount(0, at: selected) }
        guard inventory.slots[selected].count == 0 else {
            time += 1
            return
        }

        vanish(selected)
        guard step == .browse else { return }

        selection = .item
        step = .leaveWithItem
    }

    private mutating func moveLook(_ pad: MenuPad) {
        switch step {
        case .open:
            lookTime = min(lookTime + 1, Self.openingLength)
            if lookTime == Self.openingLength { step = .look }
        case .look:
            lookTime = min(lookTime + 1, Self.lookLength)
            guard lookTime == Self.lookLength, pad.hasClicked(.action) || pad.hasClicked(.cancel) else { return }

            step = .close
            lookTime = 0
            frameTime = 0
        default:
            lookTime += Self.closingSpeed
            guard lookTime > Self.openingLength else { return }

            step = .browse
            selection = .item
            lookTime = 0
            frameTime = 0
        }
    }
}
