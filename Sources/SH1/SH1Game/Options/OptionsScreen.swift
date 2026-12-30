import SH1Assets

/// The options: GameState_Options_Update. One tick is one picture of the PAL original.
///
/// Custom. The main page also leads to the pages of the host.
package struct OptionsScreen: Sendable {
    /// `e_OptionsMenuState`
    package enum Page: Equatable, Sendable {
        case main
        case extra
        case brightness
        case pad(PadPage)
        case position(PositionPage)
        /// The page of ``pages`` with this number.
        case settings(Int)
    }

    /// Where the player comes from.
    enum Origin { case title, inventory, game }

    /// Pictures before a page without a list shows and takes buttons.
    private static let darkPictures = 2
    private static let volumeStep = 8

    package private(set) var page = Page.main
    package private(set) var cursor = OptionCursor()
    package private(set) var options: GameOptions
    /// The pages of the host, as they are now.
    package private(set) var pages: [SettingsPage]
    /// Pictures since the screen has opened, for the arrows that glow.
    package private(set) var frame = 0
    /// What is down, for the frames of the arrows.
    package private(set) var held = Set<MenuButton>()
    private(set) var effects = [MenuEffect]()
    /// What the last tick asks of the host.
    private(set) var request: SettingsRequest?
    private let origin: Origin
    /// The page that comes once the picture is black. Nil for the way out.
    private var next: Page??
    /// Where the line stands on the pages that the player has left, the main page first.
    private var trail = [(page: Page, cursor: OptionCursor)]()
    /// Pictures since the page has opened.
    private var age = 0
    private var isInverted = false

    /// - Parameters:
    ///   - options: What applies now.
    ///   - pages: What the host adds.
    init(_ options: GameOptions, pages: [SettingsPage], from origin: Origin) {
        self.options = options
        self.pages = pages
        self.origin = origin
    }

    /// Whether the language can change, which only the main menu allows.
    package var choosesLanguage: Bool { origin == .title }
    /// The pages that the main page leads to.
    package var listedPages: [SettingsPage] { pages.filter(\.isListed) }
    /// How many entries the list has. Zero for a page without one.
    package var count: Int {
        switch page {
        case .main: OptionEntry.allCases.count + listedPages.count
        case .extra: options.hasRewards ? ExtraOptionEntry.allCases.count : ExtraOptionEntry.plainCount
        case .settings(let index): pages[index].entries.count
        case .brightness, .pad, .position: 0
        }
    }

    /// The host has changed something, or has done what the player asked for.
    mutating func update(_ pages: [SettingsPage]) {
        guard pages.map(\.id) == self.pages.map(\.id) else { return }

        self.pages = pages
        if case .settings = page, cursor.selected >= count { cursor.move(to: 0) }
    }

    /// The host has changed the options itself.
    mutating func update(_ options: GameOptions) { self.options = options }

    mutating func tick(_ pad: MenuPad, screen: BlackScreen) {
        effects = []
        request = nil
        frame += 1
        held = pad.held
        if let next {
            finish(next, pad: pad, screen: screen)
            return
        }

        age += 1
        switch page {
        case .main:
            if age == 1 { effects.append(.fade(.reveals)) }
            tickMain(pad)
        case .extra:
            if age == 1 { effects.append(.fade(.reveals)) }
            tickExtra(pad)
        case .settings(let index):
            if age == 1 { effects.append(.fade(.reveals)) }
            tickSettings(index, pad)
        case .brightness:
            if age == Self.darkPictures { effects.append(.fade(.reveals)) }
            if age > Self.darkPictures { tickBrightness(pad) }
        case .pad(var keys):
            if age == 1 { effects.append(.fade(.reveals)) }
            effects += keys.tick(pad, bindings: &options.bindings)
            page = .pad(keys)
            if keys.isLeaving { next = .some(.main) }
        case .position(var position):
            if age == Self.darkPictures { effects.append(.fade(.reveals)) }
            if age > Self.darkPictures { effects += position.tick(pad, options: &options) }
            position.advance()
            page = .position(position)
            isInverted = position.isInverted
            if age > Self.darkPictures, pad.hasClicked(.cancel) { leave(with: .declines) }
        }
    }

    // MARK: - From page to page

    private mutating func finish(_ next: Page?, pad: MenuPad, screen: BlackScreen) {
        // The controls still answer the directions with a sound.
        if case .pad(var keys) = page { effects += keys.tick(pad, bindings: &options.bindings) }
        guard screen.isBlack else { return }

        guard let next else {
            effects.append(.leave)
            return
        }
        self.next = nil
        age = 0
        if let last = trail.last, last.page == next {
            trail.removeLast()
            cursor = last.cursor
            // Reading the extra options starts the main page anew.
            if page == .extra { cursor = OptionCursor() }
        } else {
            trail.append((page, cursor))
            cursor = OptionCursor()
        }
        page = next
    }

    private mutating func open(_ page: Page) {
        effects += [.call(.accepts), .fade(.covers)]
        next = .some(page)
    }

    /// Back to where the player comes from.
    private mutating func leave(with cue: StorySounds.Cue) {
        effects += [.call(cue), .fade(.covers)]
        next = .some(trail.last?.page)
    }

    // MARK: - Lists

    /// - Returns: Whether the line stands still, so that the buttons work.
    private mutating func tickCursor(_ pad: MenuPad) -> Bool {
        cursor.advance()
        guard cursor.isStill else { return false }

        // The button that has opened the options from the game closes them too.
        if origin == .game, !pad.hasClicked(.enter), pad.hasClicked(.options) {
            effects += [.call(.declines), .fade(.covers)]
            next = .some(nil)
            return false
        }

        if pad.pulsed.contains(.up) { move(by: -1) }
        if pad.pulsed.contains(.down) { move(by: 1) }
        return true
    }

    private mutating func move(by step: Int) {
        let entries = (1...max(1, count)).map { (cursor.selected + step * $0 + count * $0) % max(1, count) }
        guard let entry = entries.first(where: canSelect) else { return }

        effects.append(.call(.choice))
        cursor.move(to: entry)
    }

    /// Whether the line stops at an entry.
    private func canSelect(_ entry: Int) -> Bool {
        switch page {
        case .main: choosesLanguage || entry != OptionEntry.language.rawValue
        case .settings(let index):
            pages[index].entries.indices.contains(entry) && pages[index].entries[entry].canBeSelected
        default: true
        }
    }

    private mutating func tickMain(_ pad: MenuPad) {
        guard tickCursor(pad) else { return }

        if let entry = OptionEntry(rawValue: cursor.selected) {
            change(entry, pad)
        } else if pad.hasClicked(.enter) {
            let id = listedPages[cursor.selected - OptionEntry.allCases.count].id
            pages.firstIndex { $0.id == id }.map { open(.settings($0)) }
        }
        guard !pad.hasClicked(.enter) else { return }

        if pad.hasClickedShoulder {
            open(.extra)
        } else if pad.hasClicked(.cancel), cursor.selected != OptionEntry.exit.rawValue {
            effects.append(.call(.declines))
            cursor.move(to: OptionEntry.exit.rawValue)
        }
    }

    private mutating func change(_ entry: OptionEntry, _ pad: MenuPad) {
        let turns = pad.hasClicked(.left) || pad.hasClicked(.right)
        switch entry {
        case .exit: if pad.hasClicked(.enter) || pad.hasClicked(.cancel) { leave(with: .declines) }
        case .brightness: if pad.hasClicked(.enter) { open(.brightness) }
        case .controller: if pad.hasClicked(.enter) { open(.pad(PadPage())) }
        case .screenPosition: if pad.hasClicked(.enter) { open(.position(PositionPage(isInverted: isInverted))) }
        case .vibration: if turns { toggle(\.vibrates) }
        case .autoLoad: if turns { toggle(\.loadsAtOnce) }
        case .sound: if turns { toggle(\.isMono) }
        case .musicVolume:
            changeVolume(\.musicVolume, pad)
            options.heardMusicVolume = nil
        case .effectsVolume:
            changeVolume(\.effectsVolume, pad)
            // A slip of the original: as soon as the line stands here, the music plays as loud as the effects. That
            // lasts until the line stands on the music again.
            options.heardMusicVolume = options.effectsVolume
        case .language: if turns { cycle(\.language, forward: pad.hasClicked(.right)) }
        }
    }

    private mutating func tickExtra(_ pad: MenuPad) {
        if tickCursor(pad), let entry = ExtraOptionEntry(rawValue: cursor.selected) { change(entry, pad) }
        // The way back does not wait for the line.
        guard next == nil, pad.hasClicked(.cancel) || pad.hasClickedShoulder else { return }

        leave(with: pad.hasClicked(.cancel) ? .declines : .accepts)
    }

    private mutating func change(_ entry: ExtraOptionEntry, _ pad: MenuPad) {
        guard pad.hasClicked(.left) || pad.hasClicked(.right) else { return }

        switch entry {
        case .weaponControl: toggle(\.holdsToAim)
        case .bloodColor: cycle(\.bloodColor, forward: pad.hasClicked(.right))
        case .viewControl: toggle(\.reversesView)
        case .retreatTurn: toggle(\.reversesRetreat)
        case .movement: toggle(\.reversesRun)
        case .autoAiming: toggle(\.aimsForPlayer)
        case .viewMode: toggle(\.usesSelfView)
        case .bulletFactor:
            let count = options.bulletFactors, step = pad.hasClicked(.right) ? 1 : count - 1
            options.bulletFactor = (options.bulletFactor + step) % count
            effects.append(.call(.choice))
        }
    }

    /// Custom, after the extra options.
    private mutating func tickSettings(_ index: Int, _ pad: MenuPad) {
        if tickCursor(pad), pages[index].entries.indices.contains(cursor.selected) {
            choose(cursor.selected, on: index, pad)
        }
        if next == nil, pad.hasClicked(.cancel) { leave(with: .declines) }
    }

    private mutating func choose(_ number: Int, on index: Int, _ pad: MenuPad) {
        let entry = pages[index].entries[number]
        guard entry.isEnabled else { return }

        switch entry.kind {
        case .choice(let words, let selected):
            // Enter turns a value too, since these lists have nothing to confirm.
            let isBack = pad.hasClicked(.left)
            guard isBack || pad.hasClicked(.right) || pad.hasClicked(.enter), !words.isEmpty else { return }

            let choice = (selected + (isBack ? words.count - 1 : 1)) % words.count
            pages[index].entries[number].kind = .choice(words, selected: choice)
            request = .choose(entry.id, choice)
            effects.append(.call(.choice))
        case .action:
            guard pad.hasClicked(.enter) else { return }

            request = .perform(entry.id)
            effects.append(.call(.accepts))
        case .link(let id):
            guard pad.hasClicked(.enter), let page = pages.firstIndex(where: { $0.id == id }) else { return }

            open(.settings(page))
        }
    }

    // MARK: - Values

    private mutating func toggle(_ option: WritableKeyPath<GameOptions, Bool>) {
        options[keyPath: option].toggle()
        effects.append(.call(.choice))
    }

    private mutating func cycle<Value: CaseIterable & RawRepresentable>(
        _ option: WritableKeyPath<GameOptions, Value>, forward: Bool
    ) where Value.RawValue == Int {
        let count = Value.allCases.count
        let next = (options[keyPath: option].rawValue + (forward ? 1 : count - 1)) % count
        if let value = Value(rawValue: next) { options[keyPath: option] = value }
        effects.append(.call(.choice))
    }

    private mutating func changeVolume(_ option: WritableKeyPath<GameOptions, Int>, _ pad: MenuPad) {
        let volume = options[keyPath: option], limits = GameOptions.volumeLimits
        for (button, step, end) in [
            (.right, Self.volumeStep, limits.upperBound), (.left, -Self.volumeStep, limits.lowerBound),
        ] as [(MenuButton, Int, Int)] {
            if volume != end, pad.pulsed.contains(button) { effects.append(.call(.choice)) }
            if volume == end, pad.hasClicked(button) { effects.append(.call(.error)) }
            if pad.pulsed.contains(button) { options[keyPath: option] += step }
        }
        options[keyPath: option] = options[keyPath: option].clamped(limits)
    }

    /// Options_BrightnessMenu_Control
    private mutating func tickBrightness(_ pad: MenuPad) {
        for (button, step) in [(.left, -1), (.right, 1)] as [(MenuButton, Int)] {
            guard pad.pulsed.contains(button), GameOptions.brightnessLimits.contains(options.brightness + step) else {
                continue
            }

            options.brightness += step
            effects.append(.call(.choice))
        }
        if pad.hasClicked(.enter) {
            leave(with: .accepts)
        } else if pad.hasClicked(.cancel) {
            leave(with: .declines)
        }
    }
}
