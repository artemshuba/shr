import SH1Assets
import SH1Game
import SHCore

/// All settings in one list over the game, which one key opens.
extension Session {
    private static let volumeStep = 8
    /// How many of the last settings SHR remembers. The menu shows fewer, and not all of them are always there.
    private static let rememberedSettings = 12

    /// What the menu lists. Each entry stands on one of the pages as well, or in the options of the original.
    var quickSections: [QuickMenu.Section] {
        let pages = Dictionary(uniqueKeysWithValues: settingsPages.map { ($0.id, $0.settings.map(\.entry)) })
        func entries(_ page: HostPage.ID) -> [SettingsPage.Entry] {
            (pages[page] ?? []).filter { if case .link = $0.kind { false } else { true } }
        }

        let rebuild = entries(.rebuild), isPreset = { (entry: SettingsPage.Entry) in entry.id == Self.presetSetting }
        return [
            QuickMenu.Section("Graphics", rebuild.filter(isPreset) + entries(.graphics)),
            QuickMenu.Section("Mods", entries(.mods)),
            QuickMenu.Section("Game", rebuild.filter { !isPreset($0) }),
            QuickMenu.Section("Options", originalSettings.map(\.entry)),
            QuickMenu.Section("Developer", entries(.developer)),
            QuickMenu.Section("Combat Test", entries(.combat)),
            QuickMenu.Section("Start Against", entries(.opponents)),
            QuickMenu.Section("Locations", entries(.locations)),
        ].filter { !$0.entries.isEmpty }
    }

    // MARK: - Input

    /// - Returns: Whether the key is one for the menu. An open menu takes them all.
    func pressQuickMenu(_ keyCode: UInt16, text: String?, hasShift: Bool, isRepeat: Bool) -> Bool {
        guard quickMenu != nil else {
            guard QuickMenuKey.opens(keyCode), isReady else { return false }

            if !isRepeat { openQuickMenu() }
            return true
        }

        if let key = QuickMenuKey(keyCode: keyCode, text: text, hasShift: hasShift), !isRepeat || key.repeats {
            pressQuickMenu(key)
        }
        return true
    }

    func pressQuickMenu(_ key: QuickMenuKey) {
        guard let quickMenu else { return }

        if key == .close {
            closeQuickMenu()
            return
        }
        guard let request = quickMenu.press(key) else { return }

        // What just happens needs the game, which goes on without the menu.
        if case .perform = request { closeQuickMenu() }
        perform(request)
    }

    /// - Returns: Whether the change of the controller is one for the menu.
    func pressQuickMenu(from previous: GamepadState, to current: GamepadState) -> Bool {
        let openers = QuickMenuKey.padOpeners
        let isOpener = current.buttons.isSuperset(of: openers) && !previous.buttons.isSuperset(of: openers)
        guard quickMenu != nil else {
            guard isOpener, isReady else { return false }

            openQuickMenu()
            return true
        }

        if isOpener { closeQuickMenu() }
        for button in current.pressed(since: previous) { QuickMenuKey(button).map(pressQuickMenu) }
        steerQuickMenu(seconds: 0)
        return true
    }

    func steerQuickMenu(seconds: Double) {
        quickMenu?.steer(gamepad.state, seconds: seconds).map(pressQuickMenu)
    }

    // MARK: - What the player has used

    /// Keeps the settings and places that the player may want again. Ways out of a game are not among them, so that no
    /// quick press leaves it.
    func recall(_ id: SettingsPage.Entry.ID) {
        guard let kind = hostSetting(id)?.entry.kind else { return }

        let isChoice = if case .choice = kind { true } else { false }
        let places = settingsPages.filter { $0.id == .locations || $0.id == .opponents }.flatMap(\.settings)
        guard isChoice || places.contains(where: { $0.entry.id == id }) else { return }

        recentSettings = Array(([id] + recentSettings.filter { $0 != id }).prefix(Self.rememberedSettings))
    }

    // MARK: - The options of the original

    /// Those with a few values. The others have pages of their own.
    var originalSettings: [HostSetting] {
        let colors: KeyValuePairs<String, GameOptions.BloodColor> = [
            "Normal": .normal, "Green": .green, "Violet": .violet, "Black": .black,
        ]
        let settings: [HostSetting] = [
            .choice(
                "brightness", "Brightness", GameOptions.brightnessLimits.map { (String($0), $0) },
                current: options.brightness, change: changing(\.brightness)),
            .toggle("vibration", "Vibration", isOn: options.vibrates, change: changing(\.vibrates)),
            .toggle("auto load", "Auto Load", isOn: options.loadsAtOnce, change: changing(\.loadsAtOnce)),
            .choice(
                "speakers", "Sound", ["Stereo": false, "Mono": true], current: options.isMono,
                change: changing(\.isMono)),
            volume("music volume", "BGM Volume", \.musicVolume), volume("effects volume", "SE Volume", \.effectsVolume),
            .choice(
                "weapon control", "Weapon Control", ["Press": true, "Switch": false], current: options.holdsToAim,
                change: changing(\.holdsToAim)),
            .choice(
                "blood color", "Blood Color", colors, current: options.bloodColor, change: changing(\.bloodColor)),
            direction("view control", "View Control", \.reversesView),
            direction("retreat turn", "Retreat Turn", \.reversesRetreat),
            direction("walk control", "Walk/Run Control", \.reversesRun),
            .toggle("auto aiming", "Auto Aiming", isOn: options.aimsForPlayer, change: changing(\.aimsForPlayer)),
        ]
        return settings + (options.hasRewards ? rewards : [])
    }

    /// The two that come with the end of the game.
    private var rewards: [HostSetting] {
        [
            .choice(
                "view mode", "View Mode", ["Normal": false, "Self View": true], current: options.usesSelfView,
                change: changing(\.usesSelfView)),
            .choice(
                "bullet adjust", "Bullet Adjust", (0..<options.bulletFactors).map { ("x\($0 + 1)", $0) },
                current: options.bulletFactor, change: changing(\.bulletFactor)),
        ]
    }

    private func direction(_ id: String, _ title: String, _ option: WritableKeyPath<GameOptions, Bool>) -> HostSetting {
        .choice(
            id, title, ["Normal": false, "Reverse": true], current: options[keyPath: option], change: changing(option))
    }

    /// As many steps as the bar in the options has notches.
    private func volume(_ id: String, _ title: String, _ option: WritableKeyPath<GameOptions, Int>) -> HostSetting {
        let step = Self.volumeStep, volumes = stride(from: 0, through: GameOptions.volumeLimits.upperBound, by: step)
        return .choice(
            id, title, volumes.map { (String($0 / step), $0) }, current: options[keyPath: option] / step * step
        ) { [weak self] volume in
            self?.changeOptions {
                $0[keyPath: option] = volume
                $0.heardMusicVolume = nil
            }
        }
    }

    private func changing<Value>(_ option: WritableKeyPath<GameOptions, Value>) -> @MainActor (Value) -> Void {
        { [weak self] value in self?.changeOptions { $0[keyPath: option] = value } }
    }
}
