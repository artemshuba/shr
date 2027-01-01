import SH1Assets

/// The inventory, the paper map, the list of saves and the options: SysState_StatusMenu_Update,
/// SysState_MapScreen_Update, SysState_SaveMenu_Update and SysState_OptionsMenu_Update.
extension World {
    /// EventFlag_SeenSaveScreen. The words before the first save come only once.
    private static let savedOnceFlag = 186
    /// Q12.
    private static let second = 4096.0
    /// Seconds: three times 290 hours, and 130 more.
    private static let longestTime = 1000.0 * 3600

    // MARK: - For the picture

    package var isMenuOpen: Bool { menu != nil }
    /// Whether this way of playing has the inventory and the paper map.
    ///
    /// Combat Test has them only on the merry-go-round, where something from the inventory can end the fight.
    package var hasMenus: Bool { hasOptions && (!isPractice || carousel != nil) }
    package var hasOptions: Bool { map.menus != nil && controlling }
    /// Whether a menu has the screen to itself.
    package var isWorldHidden: Bool { menu?.hidesWorld == true }
    package var inventoryScreen: InventoryScreen? {
        if case .inventory(let screen) = menu?.page { return screen }
        return nil
    }
    package var mapScreen: PaperMapScreen? {
        if case .map(let screen, _) = menu?.page { return screen }
        return nil
    }
    /// What Harry has written on the map that is open.
    package var mapMarks: [PaperMapTables.Mark] {
        mapScreen?.marks.filter { events.flags.contains($0.flag) } ?? []
    }
    package var saveScreen: SaveScreen? {
        if case .saves(let screen) = menu?.page { return screen }
        return nil
    }
    package var optionsScreen: OptionsScreen? {
        if case .options(let screen, _) = menu?.page { return screen }
        return nil
    }
    /// The text over the world.
    var notice: MessageScene? {
        if case .notice(let scene, _) = menu?.page { return scene }
        return nil
    }

    // MARK: - Buttons

    /// The buttons that open the inventory, the paper map and the options, and the one that stops the game, do so in the
    /// next tick, if Harry is free.
    package mutating func menuKey(_ button: MenuButton, down: Bool) { menuInput.set(button, down: down) }

    /// A button of the pad has gone down, whatever it does.
    package mutating func padPress(_ button: PadButton) { menuInput.press(button) }

    /// Lets go of every button, also of those whose release will never come.
    package mutating func releaseMenuKeys() {
        for button in MenuButton.allCases { menuInput.set(button, down: false) }
    }

    /// SysState_Gameplay_Update, once no event has begun. A press at any other time is lost.
    mutating func openMenu() {
        let presses = menuInput.takePresses()
        // A practice fight stays as it has ended, so the options are the way to the next one.
        let isDead = encounter?.scene.injury.dead == true
        guard script == nil, gameOver == nil, !isDead || isPractice else { return }
        guard !presses.contains(.pause) else {
            pause()
            return
        }
        guard let menus = map.menus, isDead || encounter?.scene.isAttacking != true else { return }

        if presses.contains(.inventory), hasMenus, !isDead {
            openInventory(menus)
        } else if presses.contains(.map), hasMenus, !isDead {
            openPaperMap(menus)
        } else if presses.contains(.options) {
            show(.opening(.options))
            screen.start(.covers)
        } else {
            return
        }
        hasMenuMusic = true
        encounter?.scene.stop()
    }

    private mutating func openInventory(_ menus: MenuAssets) {
        bringBlaster()
        let condition = encounter?.scene.condition ?? StoryCondition()
        var wanted = Set(events.wantedItems(at: player.groundPosition, yaw: player.yaw, worldLit: isLit).keys)
        if canTreatCybil { wanted.insert(.unknownLiquid) }
        let context = InventoryContext(
            isLit: isLit, ignoresFlashlight: encounter?.scene.night?.flashlight == nil,
            hasPaperMap: belongings.hasPaperMap, hasTownMap: belongings.hasTownMap, wantedItems: wanted,
            letters: menus.letters, difficulty: difficulty)
        let counts = Dictionary(
            uniqueKeysWithValues: belongings.inventory(with: condition).map { (StoryItem(rawValue: $0), $1) })
        let inventory = Inventory(
            counts, equipped: condition.weaponInHand.flatMap { StoryItem($0) }, map: map.location.name.id)
        show(
            .inventory(
                InventoryScreen(
                    inventory, selected: belongings.selectedSlot, health: condition.health,
                    healing: condition.healing, isFlashlightOn: condition.isFlashlightOn,
                    isRadioOn: belongings.isRadioOn, context: context)))
        reveal()
    }

    /// GameState_ItemScreens_Update: the Hyper Blaster is there with the first look into the inventory.
    private mutating func bringBlaster() {
        guard map.location != .opening, playthrough.bringsBlaster,
            encounter?.scene.carried.contains(.blaster) == false
        else { return }

        take(.hyperBlaster, count: 1)
    }

    private mutating func openPaperMap(_ menus: MenuAssets) {
        let reason: MenuAssets.Notice? =
            if !belongings.hasPaperMap { .noMap } else if !isLit { .tooDarkForMap } else { nil }
        if let reason {
            if let pages = menus.notices[reason] { show(.notice(MessageScene(pages), nil)) }
            return
        }

        show(.opening(.map))
        screen.start(.covers)
    }

    mutating func show(_ page: GameMenu.Page) {
        menu = GameMenu(page, holding: menuInput.buttons)
        menuInput.clearPresses()
    }

    /// Screen_FadeStart from black.
    private mutating func reveal() {
        screen = .black
        screen.start(.reveals)
    }

    // MARK: - Each tick

    /// Nothing but the menu and the music go on.
    mutating func advanceMenu(raw: Int) {
        guard var menu else { return }

        // The world stands still, so there is no step to blend. The tick that has opened the menu has left one.
        previousStep = nil
        if menu.hidesWorld { encounter?.scene.hide() }
        tickMusic(isDead: false)
        if case .notice(let scene, let target) = menu.page {
            advance(scene, before: target, raw: raw)
            return
        }
        if case .paused(let page) = menu.page {
            advance(page, raw: raw)
            return
        }

        // Every update of a demo is a picture.
        guard demo != nil || menu.isFrame() else {
            self.menu = menu
            return
        }

        menu.read(menuInput)
        menuInput.clearPresses()
        self.menu = menu
        switch menu.page {
        case .notice, .paused: break
        case .opening(let target): if screen.isBlack { open(target) }
        case .inventory(let page): advance(page, pad: menu.pad)
        case .map(let page, let inventory): advance(page, over: inventory, pad: menu.pad)
        case .saves(let page): advance(page, pad: menu.pad)
        case .options(let page, let inventory): advance(page, over: inventory, pad: menu.pad)
        case .results(let page): advance(page, pad: menu.pad)
        }
    }

    private mutating func advance(_ incoming: MessageScene, before target: GameMenu.Target?, raw: Int) {
        var scene = incoming
        let presses = menuInput.takePresses()
        let confirms = !presses.isDisjoint(with: [.enter, .cancel])
        let isOver = scene.tick(
            raw: raw, confirm: confirms, isFrozen: true, player: &player, collision: collision)
        menu?.page = .notice(scene, target)
        if let target {
            guard isOver else { return }

            if case .save = target { events.setFlag(Self.savedOnceFlag) }
            menu?.page = .opening(target)
            screen.start(.covers)
        } else if isOver || presses.contains(.map) {
            leaveMenu()
        }
    }

    private mutating func open(_ target: GameMenu.Target) {
        switch target {
        case .map:
            let page = paperMapScreen(isFromInventory: false)
            menu?.page = .map(page, inventory: nil)
        case .options:
            menu?.page = .options(OptionsScreen(options, pages: settingsPages, from: .game), inventory: nil)
        case .save(let place):
            let story = saveStory(at: player.groundPosition, facing: player.yaw)
            let record = SaveRecord(story, in: map.location.name, at: place)
            menu?.page = .saves(SaveScreen(.save(record), card: saveCard))
        }
    }

    private func paperMapScreen(isFromInventory: Bool) -> PaperMapScreen {
        let place = CombatSpace.native(player.position), page = belongings.paperMap
        let harry = map.menus.flatMap {
            PaperMapPlace(
                on: page, current: page, in: map.location.name, at: [place.x, place.z],
                heading: GroanerMovement.units(player.yaw), tables: $0.paperMaps)
        }
        return PaperMapScreen(
            page: page, harry: harry, owned: belongings.paperMaps, tables: map.menus?.paperMaps,
            isFromInventory: isFromInventory)
    }

    private mutating func advance(_ incoming: InventoryScreen, pad: MenuPad) {
        var page = incoming
        page.tick(pad, screen: screen, random: &random)
        menu?.page = .inventory(page)
        guard apply(page.effects) else { return }

        switch page.exit {
        case .map:
            let map = paperMapScreen(isFromInventory: true)
            menu?.page = .map(map, inventory: page)
        case .options:
            let options = OptionsScreen(options, pages: settingsPages, from: .inventory)
            menu?.page = .options(options, inventory: page)
        case .game, nil:
            finish(page)
        }
    }

    private mutating func advance(_ incoming: PaperMapScreen, over inventory: InventoryScreen?, pad: MenuPad) {
        var page = incoming
        page.tick(pad, screen: screen)
        menu?.page = .map(page, inventory: inventory)
        guard apply(page.effects) else { return }

        if var inventory {
            inventory.reopen(from: .map)
            menu?.page = .inventory(inventory)
        } else {
            leaveMenu()
        }
        reveal()
    }

    /// What the player changes takes effect at once.
    private mutating func advance(_ incoming: OptionsScreen, over inventory: InventoryScreen?, pad: MenuPad) {
        var page = incoming
        page.tick(pad, screen: screen)
        options = page.options
        if let request = page.request { settingsRequests.append(request) }
        menu?.page = .options(page, inventory: inventory)
        guard apply(page.effects) else { return }

        if var inventory {
            inventory.reopen(from: .options)
            menu?.page = .inventory(inventory)
        } else {
            leaveMenu()
        }
        reveal()
    }

    /// The host has changed the options itself, also while their screen is open.
    package mutating func updateOptions(_ options: GameOptions) {
        self.options = options
        guard case .options(var page, let inventory) = menu?.page else { return }

        page.update(options)
        menu?.page = .options(page, inventory: inventory)
    }

    /// The host has other pages now, or other values on them.
    package mutating func updateSettings(_ pages: [SettingsPage]) {
        settingsPages = pages
        guard case .options(var page, let inventory) = menu?.page else { return }

        page.update(pages)
        menu?.page = .options(page, inventory: inventory)
    }

    private mutating func advance(_ incoming: SaveScreen, pad: MenuPad) {
        var page = incoming
        page.tick(pad, screen: screen)
        menu?.page = .saves(page)
        switch page.outcome {
        case .write(let card, let record): keep(card, with: record)
        case .load(let record): loadedGame = record
        case nil: break
        }
        guard apply(page.effects) else { return }
        if case .save(let record) = page.mode, record.isNextGame {
            end = .finished
            return
        }

        leaveMenu()
        if case .saving = script { finishSaving() }
        reveal()
    }

    /// - Returns: Whether the screen is over.
    mutating func apply(_ effects: [MenuEffect]) -> Bool {
        var isOver = false
        for effect in effects {
            switch effect {
            case .sound(let cue, let balance): playInterface(cue, balance: balance)
            case .call(let cue): playDoor(cue)
            case .fade(let fade): screen.start(fade)
            case .setFlag(let flag): events.setFlag(flag)
            case .leave: isOver = true
            }
        }
        return isOver
    }

    // MARK: - Back in the game

    /// What Harry has done in the inventory takes effect: Inventory_ExitAnimFixes and Event_Update.
    private mutating func finish(_ page: InventoryScreen) {
        keep(page)
        leaveMenu()
        reveal()
        if page.usedItem == .unknownLiquid, carousel != nil {
            events.setFlag(CarouselFlag.isTreated)
            return
        }
        guard let item = page.usedItem,
            let row = events.wantedItems(at: player.groundPosition, yaw: player.yaw, worldLit: isLit)[item]
        else { return }

        events.select(row)
        prepareSelection()
    }

    private mutating func keep(_ page: InventoryScreen) {
        let counts = page.inventory.counts
        belongings.replace(with: counts)
        belongings.isRadioOn = page.isRadioOn
        belongings.selectedSlot = page.selected
        guard var condition = encounter?.scene.condition else { return }

        condition.health = page.health
        condition.healing = page.healing
        condition.isFlashlightOn = page.isFlashlightOn
        condition.weaponInHand = page.inventory.equipped?.weapon
        condition.ammunition.keep(counts)
        encounter?.scene.resume(with: condition, player: &player)
    }

    mutating func leaveMenu() {
        menu = nil
        encounter?.scene.show()
        previousStep = nil
        menuInput.clearPresses()
        // Event_Update(true): the press that has closed the menu does nothing in the world.
        events.cancelAction()
    }

    /// The host takes the controls away.
    mutating func closeMenu() {
        if let page = inventoryScreen { keep(page) }
        switch menu?.page {
        case .map(_, let inventory?), .options(_, let inventory?): keep(inventory)
        default: break
        }
        guard menu != nil else { return }

        leaveMenu()
        screen = .clear
    }

    // MARK: - Saves

    /// Whether ``openSavedGames()`` does anything now: in the options, and as soon as they could open.
    package var canOpenSavedGames: Bool {
        hasMenus && !isDemo && !isPractice && (menu == nil || optionsScreen != nil) && movieFrame == nil
            && gameOver == nil && !holdsFrames
    }

    /// The list of saves to go on from. Custom: the original has it on its title screen.
    package mutating func openSavedGames() {
        guard canOpenSavedGames else { return }

        closeMenu()
        cutVoice()
        previousStep = nil
        encounter?.scene.stop()
        show(.saves(SaveScreen(.load, card: saveCard)))
        screen = .black
    }

    /// Harry reads a notebook. The world waits until the list of saves is gone.
    mutating func startSaving(at place: Int) {
        guard let menus = map.menus else {
            events.leaveOut()
            return
        }

        script = .saving
        previousStep = nil
        encounter?.scene.stop()
        let target = GameMenu.Target.save(place: place)
        let isKnown = events.flags.contains(Self.savedOnceFlag) || place == SaveRecord.nextFear || place == 0
        if !isKnown, let pages = menus.notices[.saveGame] {
            show(.notice(MessageScene(pages), target))
        } else {
            show(.opening(target))
            screen.start(.covers)
        }
    }

    private mutating func finishSaving() {
        _ = events.beginTick(at: player.groundPosition, yaw: player.yaw)
        completeEvent()
    }

    /// The host writes the card to its file. Harry comes back to this save after his death.
    private mutating func keep(_ card: SaveCard, with record: SaveRecord) {
        saveCard = card
        savedCard = card
        guard !record.isNextGame else { return }

        saveCount = record.count
        autosave = record
    }

    /// Game_TimerUpdate. The clock stands still in movies, and while another place loads or the player saves.
    mutating func countTime(raw: Int) {
        guard !holdsFrames, saveScreen == nil, resultsScreen == nil, gameOver == nil else { return }

        playTime = min(playTime + Double(raw) / Self.second, Self.longestTime)
    }

    // MARK: - Music

    /// What the music listens to while a menu is open.
    func describeMenu(_ scene: inout MusicScene) {
        scene.isInMenu = hasMenuMusic
        guard let menu else { return }

        switch menu.page {
        case .notice, .opening, .paused: scene.holdsTime = true
        case .inventory(let page): scene.screen = .inventory(isClosing: page.exit != nil)
        case .map: break
        // The one that the inventory opens leaves the music as it is.
        case .options(_, let inventory): scene.holdsTime = inventory != nil
        case .saves(let page): scene.screen = .save(isFadingOut: page.isFadingOut)
        case .results(let page): scene.screen = .inventory(isClosing: page.isStartingAnew)
        }
    }
}
