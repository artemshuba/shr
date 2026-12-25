import SH1Assets

/// Inventory_Update: what the buttons do.
extension InventoryScreen {
    /// Half to one side, which most sounds of the menu have.
    private static let left = -64, right = 64
    /// The selection of the things is ready before the frame has arrived.
    private static let earlyTime = 3
    /// The frame starts again from here while the things turn.
    private static let scrollTime = 2
    /// EventFlag_M2S00_PickupMap, and the mark that the key of the antique shop leaves on that map.
    private static let townMapFlag = 171, antiqueShopMark = 944

    mutating func answer(_ pad: MenuPad) {
        frameTime = min(frameTime + 1, SelectionFrames.duration)
        if frameTime == SelectionFrames.duration { oldSelection = selection }
        guard step == .browse, frameTime > (selection == .item ? Self.earlyTime : SelectionFrames.duration - 1) else {
            return
        }

        switch selection {
        case .item: browseItems(pad)
        case .hand: browseHand(pad)
        case .exit: browseExit(pad)
        case .options: browseOptions(pad)
        case .map: browseMap(pad)
        case .itemCommand: choose(pad, for: selected)
        case .handCommand: inventory.equippedSlot.map { choose(pad, for: $0) }
        case .look: frameTime = 1
        case .health: break
        }
    }

    // MARK: - The five places

    private mutating func browseItems(_ pad: MenuPad) {
        let isReady = frameTime == SelectionFrames.duration
        if pad.held.contains(.left) && (isScrolling || isReady) {
            turn(.left)
        } else if pad.held.contains(.right) && (isScrolling || isReady) {
            turn(.right)
        } else if pad.hasClicked(.up) && isReady {
            frameTime = 1
            if inventory.equipped != nil { move(to: .hand) }
        } else if isReady && (pad.hasClicked(.cancel) || pad.hasClicked(.down)) {
            move(to: .exit, sound: pad.hasClicked(.down) ? .choice : .declines)
        } else if isReady && pad.hasClicked(.enter) {
            openCommands()
        } else if pad.hasClicked(.inventory) {
            close()
        } else {
            isScrolling = false
        }
    }

    private mutating func turn(_ way: ItemRing.Way) {
        isScrolling = true
        frameTime = Self.scrollTime
        line = 0
        play(.choice, way == .left ? Self.left : Self.right)
        let step = way == .left ? inventory.slotCount - 1 : 1
        selected = (selected + step) % inventory.slotCount
        ring.turn(way, to: selected)
    }

    private mutating func openCommands() {
        let slot = inventory.slots[selected]
        if slot.item == .flauros || slot.item == .flashlight && context.ignoresFlashlight {
            play(.error, Self.right)
        } else if slot.command == .none {
            step = .refuse
            play(.error, Self.right)
        } else {
            frameTime = 1
            line = 0
            guard slot.command != .empty else { return }

            selection = .itemCommand
            play(.accepts, Self.right)
        }
    }

    private mutating func browseHand(_ pad: MenuPad) {
        if pad.hasClicked(.down) {
            move(to: .item)
        } else if pad.hasClicked(.enter) {
            frameTime = 1
            line = 0
            guard let slot = inventory.equippedSlot, inventory.slots[slot].command != .empty else { return }

            selection = .handCommand
            play(.accepts)
        } else if pad.hasClicked(.cancel) {
            move(to: .exit, sound: .declines)
        } else if pad.hasClicked(.inventory) {
            close()
        }
    }

    private mutating func browseExit(_ pad: MenuPad) {
        if pad.hasClicked(.up) {
            move(to: .item)
        } else if pad.hasClicked(.left) {
            move(to: .options, balance: Self.left)
        } else if pad.hasClicked(.right) {
            move(to: .map, balance: Self.right)
        } else if !pad.clicked.isDisjoint(with: [.inventory, .enter, .cancel]) {
            close()
        }
    }

    private mutating func browseOptions(_ pad: MenuPad) {
        if pad.hasClicked(.up) {
            move(to: .item)
        } else if pad.hasClicked(.right) || pad.hasClicked(.cancel) {
            move(to: .exit, sound: pad.hasClicked(.cancel) ? .declines : .choice)
        } else if pad.hasClicked(.enter) {
            play(.accepts, Self.left)
            leave(for: .options)
        } else if pad.hasClicked(.inventory) {
            close()
        }
    }

    private mutating func browseMap(_ pad: MenuPad) {
        if pad.hasClicked(.up) {
            move(to: .item)
        } else if pad.hasClicked(.left) || pad.hasClicked(.cancel) {
            move(to: .exit, sound: pad.hasClicked(.cancel) ? .declines : .choice)
        } else if pad.hasClicked(.enter) {
            guard context.isLit && context.hasPaperMap else {
                play(.error, Self.right)
                return
            }

            play(.accepts, Self.right)
            leave(for: .map)
        } else if pad.hasClicked(.inventory) {
            close()
        }
    }

    // MARK: - Commands

    private mutating func choose(_ pad: MenuPad, for slot: Int) {
        let command = inventory.slots[slot].command
        if pad.pulsed.contains(.down) {
            if line < command.choices - 1 { moveLine(by: 1) }
        } else if pad.pulsed.contains(.up) {
            if line > 0 { moveLine(by: -1) }
        } else if pad.hasClicked(.enter) {
            frameTime = 1
            carryOut(command, on: slot)
            play(step == .refuse ? .error : .accepts, Self.right)
        } else if pad.hasClicked(.cancel) {
            line = 0
            move(to: .item, sound: .declines)
        }
    }

    private mutating func moveLine(by change: Int) {
        frameTime = 1
        line += change
        play(.choice, Self.right)
    }

    private mutating func carryOut(_ command: InventoryCommand, on slot: Int) {
        let reload = slot == inventory.equippedSlot ? Step.reloadHand : .reload
        switch command {
        case .switchOnOrOff:
            selection = .item
            switchThing(at: slot, on: line == 0)
        case .useOrLook where line == 1, .look: look(at: slot)
        case .use, .useOrLook: use(slot)
        case .heal:
            selection = .health
            step = .heal
        case .reload: step = reload
        case .equipOrReload where line == 1, .unequipOrReload where line == 1: step = reload
        case .equip, .equipOrReload:
            selection = .hand
            step = .equip
        case .unequip, .unequipOrReload:
            selection = .hand
            step = .unequip
        case .none, .empty: break
        }
    }

    private mutating func switchThing(at slot: Int, on isOn: Bool) {
        switch inventory.slots[slot].item {
        case .flashlight: isFlashlightOn = isOn
        case .radio: isRadioOn = isOn
        default: break
        }
    }

    private mutating func look(at slot: Int) {
        guard context.isLit else {
            step = .complain
            return
        }

        selection = .look
        step = .open
        if inventory.slots[slot].item == .antiqueShopKey, context.hasTownMap { ask(.setFlag(Self.antiqueShopMark)) }
    }

    // MARK: - Helpers

    private mutating func move(to next: Selection, sound: StorySounds.Cue = .choice, balance: Int = 0) {
        frameTime = 1
        selection = next
        play(sound, balance)
    }

    /// The button that opens the inventory closes it from everywhere.
    private mutating func close() {
        play(.declines)
        leave(for: .game)
    }

    private mutating func leave(for exit: Exit) {
        ask(.fade(.covers))
        step = .leave(exit)
    }

    private mutating func play(_ cue: StorySounds.Cue, _ balance: Int = 0) { ask(.sound(cue, balance: balance)) }
}
