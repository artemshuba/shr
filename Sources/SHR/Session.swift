import AppKit
import Mods
import SH1Assets
import Observation
import SH1Game
import SH1Rendering
import SHCore
import SHInput
import UniformTypeIdentifiers

/// Keep the same runtime when a new disc or location is loaded.
@MainActor @Observable
final class Session {
    /// Why the game is held. It runs only while no reason remains.
    private enum Suspension {
        case inactive, panel, loading, quickMenu
    }

    private static let padLayoutKey = "gamepadLayout"
    private static let movementKey = "movementStyle"
    private static let lookKey = "cameraLook"
    private static let soundKey = "soundStyle"
    private static let optionsKey = "gameOptions"
    private static let graphicsKey = "graphics"
    /// Holds what ``graphicsKey`` has not replaced yet.
    private static let presetKey = "graphicsPreset"
    private static let viewKey = "fieldOfView"
    private static let frameRateKey = "showFPS"
    private static let logosKey = "skipsLogosAtOnce"
    private static let recentKey = "recentSettings"

    private let defaults: UserDefaults
    private let isMuted: Bool
    private let saveFile: SaveFile
    /// Where the player's texture pack lies. Nil if the game has none.
    private let modFolder: URL?
    /// The pictures for the mods.
    private(set) var texturePack: TexturePack.Status
    /// The saved games of the player.
    @ObservationIgnored private var saveCard = SaveCard()
    /// Whether the card on the disk could be read. If not, nothing is written over it.
    @ObservationIgnored private var isCardReadable = true
    /// What the game has kept by itself, and the hints that the player has seen. Both last until the app ends.
    @ObservationIgnored private var autosave: SaveRecord?
    /// Where the last game or menu has left the random numbers. A demo has its own.
    @ObservationIgnored private var random = CombatRandom()
    @ObservationIgnored private var seenTips = Set<Int>()
    @ObservationIgnored private var titleChoices = TitleChoices()
    @ObservationIgnored private var titleAssets: TitleAssets?
    /// The first map of a new game, which loads while its movie is on.
    @ObservationIgnored private var newGame: Task<World, any Error>?
    /// The demo that loads behind the main menu.
    @ObservationIgnored private var demo: Task<World?, any Error>?
    @ObservationIgnored private var resetButtons = ResetButtons()
    /// What the player has pressed something on last. Only a controller in use shakes.
    @ObservationIgnored private var device = InputDevice.keyboard
    private var library: Library?
    private(set) var game: LocationSession?
    /// The logos, the main menu and what belongs to it. Nil while a game is on.
    private(set) var title: TitleSession?
    private(set) var loading = false
    /// Whether ``loading`` is about a disc or a texture pack that the player has chosen. The game itself never shows that
    /// the player has to wait.
    private(set) var isReadingFiles = false
    /// Covers everything while a new game or a saved one loads.
    private(set) var loadingScreen: LoadingScreen?
    /// Every setting in one list over the picture. Nil while it is closed.
    private(set) var quickMenu: QuickMenuSession?
    /// What the player has changed last, by the entries of the settings.
    @ObservationIgnored var recentSettings: [SettingsPage.Entry.ID] {
        didSet { defaults.set(recentSettings, forKey: Self.recentKey) }
    }
    var error: String?
    var showFPS: Bool {
        didSet { defaults.set(showFPS, forKey: Self.frameRateKey) }
    }
    /// The options of the original.
    private(set) var options: GameOptions {
        didSet { keepOptions(since: oldValue) }
    }
    /// Applies to every location, and is kept as well.
    var graphics: GraphicsChoices {
        didSet {
            guard graphics != oldValue else { return }

            write(graphics, forKey: Self.graphicsKey)
            title?.isFine = prefersFineMenus
            applyGraphics()
        }
    }
    /// Degrees. Nil for the view of the original.
    var fieldOfView: Float? {
        didSet {
            game?.fieldOfView = fieldOfView
            defaults.set(fieldOfView, forKey: Self.viewKey)
        }
    }
    /// Whether the player has not asked for the original picture.
    private var prefersFineMenus: Bool { graphics.preset != .original }
    let gamepad = GamepadMonitor()
    /// Chosen by the player and kept between launches.
    var padLayout: PadLayout {
        didSet {
            changePadMap(from: PadMap(oldValue, bindings: options.bindings))
            defaults.set(padLayout.rawValue, forKey: Self.padLayoutKey)
        }
    }
    /// What the buttons of the controller do.
    var padMap: PadMap { PadMap(padLayout, bindings: options.bindings) }
    /// How far the right stick and the mouse move the camera. Also kept.
    var lookStyle: LookStyle {
        didSet {
            game?.lookStyle = lookStyle
            defaults.set(lookStyle.rawValue, forKey: Self.lookKey)
        }
    }
    /// Applies to the keyboard and the controller, and is also kept.
    var movement: MovementStyle {
        didSet {
            game?.movement = movement
            defaults.set(movement.rawValue, forKey: Self.movementKey)
        }
    }
    /// Chosen apart from the graphics, and kept as well.
    var soundStyle: SoundStyle {
        didSet {
            game?.soundStyle = soundStyle
            title?.soundStyle = soundStyle
            defaults.set(soundStyle.rawValue, forKey: Self.soundKey)
        }
    }
    /// Whether a button ends the warning and the logos at once. Counts from the next start of SHR, and is kept as well.
    var skipsLogosAtOnce: Bool {
        didSet { defaults.set(skipsLogosAtOnce, forKey: Self.logosKey) }
    }
    let isDeveloper: Bool
    /// What the next practice encounter starts with.
    var practiceRules = CombatRules()
    var hasUnlimitedAmmunition = true {
        didSet { game?.setUnlimitedAmmunition(hasUnlimitedAmmunition) }
    }
    private var stage: Stage?
    private var hero: CharacterModel?
    @ObservationIgnored private var suspensions = Set<Suspension>() {
        didSet {
            game?.isPaused = !suspensions.isEmpty
            title?.isPaused = !suspensions.isEmpty
            updateVibration()
        }
    }
    /// Whether the game plays by itself. Any button leads back to the main menu.
    var showsDemo: Bool { game?.world.isDemo == true }
    /// Whether the player has stopped the game. Other reasons to hold it do not show here.
    var isPaused: Bool { game?.world.isPaused == true }
    /// Whether there is a disc to play from, and nothing else is loading.
    var isReady: Bool { library != nil && !loading }
    /// Whether there is a place for a texture pack.
    var canInstallTexturePack: Bool { modFolder != nil }

    /// - Parameters:
    ///   - modFolder: Where the player's texture pack lies. Without it, the game has none.
    ///   - isDeveloper: Whether the settings have the pages for those who work on the game.
    init(
        defaults: UserDefaults = .standard, isMuted: Bool = false, saveFile: SaveFile = .user, modFolder: URL? = nil,
        isDeveloper: Bool = false
    ) {
        self.isDeveloper = isDeveloper
        self.defaults = defaults
        self.isMuted = isMuted
        self.saveFile = saveFile
        self.modFolder = modFolder
        texturePack = modFolder.map(TexturePack.find) ?? .missing
        padLayout = defaults.string(forKey: Self.padLayoutKey).flatMap(PadLayout.init) ?? .original
        movement = defaults.string(forKey: Self.movementKey).flatMap(MovementStyle.init) ?? .original
        lookStyle = defaults.string(forKey: Self.lookKey).flatMap(LookStyle.init) ?? .limited
        soundStyle = defaults.string(forKey: Self.soundKey).flatMap(SoundStyle.init) ?? .original
        showFPS = defaults.object(forKey: Self.frameRateKey) as? Bool ?? false
        skipsLogosAtOnce = defaults.object(forKey: Self.logosKey) as? Bool ?? true
        recentSettings = defaults.stringArray(forKey: Self.recentKey) ?? []
        fieldOfView = defaults.object(forKey: Self.viewKey) as? Float
        options = Self.read(forKey: Self.optionsKey, from: defaults) ?? GameOptions()
        graphics =
            Self.read(forKey: Self.graphicsKey, from: defaults)
            ?? GraphicsChoices(defaults.string(forKey: Self.presetKey).flatMap(GraphicsPreset.init))
        gamepad.onChange = { [weak self] in self?.gamepadChanged(from: $0, to: $1) }
        do {
            saveCard = try saveFile.read()
            options.rewards = saveCard.seenEndings
        } catch {
            isCardReadable = false
            self.error = "The saved games cannot be read. New ones will not be kept. \(error.localizedDescription)"
        }
    }

    /// Pauses the game while its window is not in front.
    func setActive(_ active: Bool) {
        if active {
            suspensions.remove(.inactive)
        } else {
            suspensions.insert(.inactive)
            gamepad.release()
        }
    }

    // MARK: - Input

    /// Whether a press has any effect now.
    func accepts(_ action: PlayerAction) -> Bool {
        if let title { return !loading && suspensions.isEmpty && title.accepts(action) }
        guard let game, !loading, suspensions.isEmpty else { return false }

        return showsDemo || game.accepts(action)
    }

    func press(_ action: PlayerAction, on device: InputDevice) {
        guard accepts(action) else { return }

        self.device = device
        if let title {
            title.input(action, down: true, from: device)
            return
        }
        if showsDemo {
            openTitle()
            return
        }

        // There is no other quick way out of a finished practice fight.
        if action == .pause, game?.combatStatus?.isOver == true {
            restart()
        } else {
            game?.input(action, down: true, from: device)
        }
    }

    func release(_ action: PlayerAction, on device: InputDevice) {
        game?.input(action, down: false, from: device)
        title?.input(action, down: false, from: device)
    }

    /// Presses what one button does now, by ``PlayerAction/performed(of:)``.
    func press(_ actions: [PlayerAction], on device: InputDevice) {
        for action in PlayerAction.performed(of: actions) { press(action, on: device) }
    }

    private func release(_ button: GamepadButton, in map: PadMap) {
        for action in map.actions(for: button) { release(action, on: .gamepad) }
    }

    /// A button held during the change would never release its old action.
    private func changePadMap(from old: PadMap) {
        for button in gamepad.state.buttons { release(button, in: old) }
        game?.padMap = padMap
    }

    private func gamepadChanged(from previous: GamepadState, to current: GamepadState) {
        // Demo_ControllerDataUpdate looks at the buttons, whatever they do, and not at the sticks.
        if showsDemo {
            if !loading, suspensions.isEmpty, !current.pressed(since: previous).isEmpty { openTitle() }
            return
        }

        // A press can depend on where the stick is now.
        game?.gamepad = current
        title?.gamepad = current
        for button in current.released(since: previous) { release(button, in: padMap) }
        guard !pressQuickMenu(from: previous, to: current) else { return }

        for button in current.pressed(since: previous) {
            if !loading, suspensions.isEmpty {
                game?.padPress(PadButton(button))
                title?.padPress(PadButton(button))
            }
            press(padMap.actions(for: button).filter(accepts), on: .gamepad)
        }
    }

    // MARK: - Commands

    /// Leaves the game for the main menu.
    ///
    /// - Parameter beginning: What comes before it.
    func openTitle(from beginning: FrontEnd.Beginning = .title) {
        closeQuickMenu()
        guard let titleAssets, !loading else { return }

        game?.stopMoving()
        game?.isPaused = true
        remember()
        game = nil
        newGame?.cancel()
        newGame = nil
        dropDemo()
        let front = FrontEnd(
            from: beginning, choices: titleChoices, card: saveCard, autosave: autosave, random: random,
            options: options, pages: settingsPages.map(\.page), skipsLogosAtOnce: skipsLogosAtOnce)
        let title = TitleSession(
            front, assets: titleAssets, isFine: prefersFineMenus, soundStyle: soundStyle,
            isMuted: isMuted,
            onSoundFailure: { [weak self] in self?.error = $0.localizedDescription },
            onRequest: { [weak self] in self?.answer($0) })
        title.gamepad = gamepad.state
        title.isPaused = !suspensions.isEmpty
        self.title = title
    }

    /// Shows the list of saves to go on from.
    func openSavedGames() {
        guard !loading else { return }

        game?.openSavedGames()
    }

    func restart() {
        guard !showsDemo else {
            openTitle()
            return
        }

        game?.reset(combatRules: game?.combatStatus == nil ? nil : practiceRules)
        showSettings()
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.message = "Open Silent Hill (Europe) • SLES-01514 • BIN or BIN.ECM"
        if let url = answer(to: panel) { open(url) }
    }

    /// Safari unpacks a zip by itself, so the player can have either.
    func chooseTexturePack() {
        let panel = NSOpenPanel()
        panel.message = "Choose the HD Textures pack, as a zip or as a folder"
        panel.prompt = "Install"
        panel.allowedContentTypes = [.zip, .folder]
        panel.canChooseDirectories = true
        if let url = answer(to: panel) { installTexturePack(from: url) }
    }

    /// Holds the game while the player looks for a file.
    private func answer(to panel: NSOpenPanel) -> URL? {
        suspensions.insert(.panel)
        defer { suspensions.remove(.panel) }

        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Replaces the pack of the player and turns its mod on. The game goes on where it was.
    func installTexturePack(from url: URL) {
        guard let modFolder, !loading else { return }

        game?.stopMoving()
        title?.releaseAll()
        loading = true
        isReadingFiles = true
        suspensions.insert(.loading)
        Task {
            defer {
                isReadingFiles = false
                endLoading()
            }
            do {
                let pack = try await Task.detached(priority: .userInitiated) {
                    try TexturePackInstaller(library: modFolder).install(url)
                }.value
                use(pack)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func use(_ pack: TexturePack) {
        texturePack = .installed(pack)
        stage?.pictures = pack.pictures
        game?.rebuildStage()
        for mod in EnabledMods.switches where mod.needsPictures { setMod(mod.id, isOn: true) }
        // The mod can have been on before, with the old pictures.
        applyGraphics()
        showSettings()
    }

    /// - Parameters:
    ///   - initial: Where the game starts. Nil for the logos and the main menu, or for the place of the practice
    ///     encounter.
    ///   - rules: The settings of the practice encounter.
    func open(_ url: URL, initial: Location? = nil, combat: Bool = false, rules: CombatRules? = nil) {
        guard !loading else { return }

        let start = initial ?? (combat ? .opening : nil), language = options.language
        game?.stopMoving()
        title?.isPaused = true
        loading = true
        isReadingFiles = true
        Task {
            defer { isReadingFiles = false }
            do {
                let (disc, hero, assets, world) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    var world: World?
                    if let start {
                        world = try await Self.load(disc, start, combat: combat, rules: rules, language: language)
                    }
                    return (disc, try disc.model("HERO"), try TitleAssets(disc), world)
                }.value
                let stage =
                    try self.stage
                    ?? Stage(
                        mods: EnabledMods.street, rooms: EnabledMods.rooms,
                        pictures: texturePack.pack?.pictures ?? PictureFolders(),
                        tick: { [weak owner = self] seconds in owner?.tick(seconds: seconds) })
                self.stage = stage
                library = disc
                self.hero = hero
                titleAssets = assets
                defaults.set(url.path, forKey: "lastDisc")
                loading = false
                if let world {
                    visit(world, hero: hero, stage: stage)
                } else {
                    forgetGame()
                    openTitle(from: .logos)
                }
            } catch {
                loading = false
                title?.isPaused = !suspensions.isEmpty
                self.error = error.localizedDescription
            }
        }
    }

    /// - Parameters:
    ///   - rules: The settings of the practice encounter.
    ///   - difficulty: For a new game.
    ///   - arrival: What Harry brings from the location before this one.
    ///   - language: What the texts are written in. It cannot change before the next map.
    private nonisolated static func load(
        _ disc: Library, _ location: Location, combat: Bool, rules: CombatRules? = nil,
        difficulty: CombatDifficulty = .normal, arrival: StorySave? = nil, language: TextLanguage
    ) async throws -> World {
        let practice = combat && (location == .opening || location.isArena)
        async let map = disc.map(
            location, loadStory: !practice, after: arrival?.flags ?? [], language: language)
        // The story of the opening ends in a nightmare with enemies, and Harry walks among them in the later maps.
        async let combatAssets = CombatAssets(disc)
        let start = try arrival ?? (practice ? nil : disc.visit(to: location))
        return try await World(
            map: map, combatAssets: combatAssets, isPractice: practice, rules: rules, difficulty: difficulty,
            arrival: start)
    }

    /// - Parameters:
    ///   - rules: The settings of the practice encounter.
    ///   - fadesIn: Whether the picture comes up from black, after a story that has led here.
    ///   - arrival: What Harry brings along.
    func select(
        _ location: Location, combat: Bool = false, rules: CombatRules? = nil, fadesIn: Bool = false,
        arrival: StorySave? = nil
    ) {
        guard let library, let hero, let stage, !loading,
            arrival != nil || location != game?.map.location || combat != (game?.combatStatus != nil)
        else { return }
        game?.stopMoving()
        title?.releaseAll()
        loading = true
        let language = options.language
        Task {
            defer { loading = false }
            do {
                let world = try await Task.detached(priority: .userInitiated) {
                    var world = try await Self.load(
                        library, location, combat: combat, rules: rules, arrival: arrival, language: language)
                    if fadesIn { world.fadeIn() }
                    return world
                }.value
                if arrival == nil {
                    visit(world, hero: hero, stage: stage)
                } else {
                    play(world, hero: hero, stage: stage)
                }
            } catch {
                self.error = error.localizedDescription
                loading = false
                // The main menu has ended with its last choice.
                if title != nil { openTitle() }
            }
        }
    }

    /// The game goes on from a save, which is also what CONTINUE leads to from now on.
    private func load(_ record: SaveRecord) {
        guard let library, !loading else { return }
        guard let location = record.location else {
            error = "This saved game is from a map that is not known."
            if title == nil { restart() } else { openTitle() }
            return
        }

        remember()
        game?.world.autosave = record
        autosave = record
        var story = record.story
        story.random = random
        let arrival = story, language = options.language
        let world = Task.detached(priority: .userInitiated) {
            var world = try await Self.load(library, location, combat: false, arrival: arrival, language: language)
            world.fadeIn()
            return world
        }
        enter(world, holding: story.weaponInHand)
    }

    /// Harry runs until the world is there, and the game begins from the black after him.
    ///
    /// - Parameter weapon: What he has in his hand.
    private func enter(_ world: Task<World, any Error>, holding weapon: Weapon?) {
        guard let library, let hero, let stage, !loading else { return }

        game?.stopMoving()
        title?.releaseAll()
        loading = true
        suspensions.insert(.loading)
        let screen = LoadingScreen(), isFine = prefersFineMenus, style = runStyle
        loadingScreen = screen
        Task {
            do {
                let painter = try await Task.detached(priority: .userInitiated) {
                    let model = try weapon.map { ($0, try CombatAssets(library)[$0].model) }
                    return RunPainter(hero: hero, weapon: model, isFine: isFine, style: style)
                }.value
                screen.begin(with: painter)
                let world = try await world.value
                await screen.finishRun()
                screen.dissolve()
                play(world, hero: hero, stage: stage)
                await screen.finish()
                endLoading()
            } catch {
                endLoading()
                self.error = error.localizedDescription
                // The main menu has ended with its last choice.
                if title != nil { openTitle() }
            }
        }
    }

    private func endLoading() {
        loadingScreen = nil
        loading = false
        suspensions.remove(.loading)
    }

    private func answer(_ request: LocationRequest) {
        switch request {
        case .leave(let location, let story?) where showsDemo: continueDemo(in: location, with: story)
        case .leave(let location, let story): select(location, fadesIn: true, arrival: story)
        case .save(let card): keep(card)
        case .load(let record): load(record)
        case .keepOptions(let options): self.options = options
        case .change(let request): perform(request)
        case .endDemo:
            // Demo_GameGlobalsRestore sets the volumes anew.
            options.heardMusicVolume = nil
            openTitle()
        case .endGame(.death):
            // MainMenu_SelectedOptionIdxReset
            titleChoices.entry = .resume
            openTitle()
        case .endGame(.finished):
            titleChoices.forgetIdleTurns()
            openTitle(from: .movie)
        }
    }

    private func answer(_ request: TitleRequest) {
        switch request {
        case .prepare(let difficulty): prepareNewGame(difficulty)
        case .start(let difficulty): startNewGame(difficulty)
        case .load(let record): load(record)
        case .keepOptions(let options): self.options = options
        case .change(let request): perform(request)
        case .prepareDemo(let id): prepareDemo(id)
        case .dropDemo: dropDemo()
        }
    }

    private func prepareNewGame(_ difficulty: CombatDifficulty) {
        guard let library else { return }

        newGame?.cancel()
        remember()
        let language = options.language, random = random
        newGame = Task.detached(priority: .userInitiated) {
            var world = try await Self.load(
                library, .opening, combat: false, difficulty: difficulty, language: language)
            world.goOn(with: random)
            world.fadeIn()
            return world
        }
    }

    /// The first map, once its movie is over. It has had the time of the movie to load.
    private func startNewGame(_ difficulty: CombatDifficulty) {
        if newGame == nil { prepareNewGame(difficulty) }
        if let newGame { enter(newGame, holding: nil) }
    }

    // MARK: - Demos

    /// The menu stays until the demo has loaded.
    private func prepareDemo(_ id: Int) {
        guard let library else { return }

        demo?.cancel()
        let language = options.language
        let demo = Task.detached(priority: .userInitiated) {
            let recording = try library.demoRecording(id)
            guard let location = Location(mapID: recording.map) else { return World?.none }

            var world = try await Self.load(
                library, location, combat: false, arrival: StorySave(recording), language: language)
            world.fadeIn()
            world.play(recording)
            return world
        }
        self.demo = demo
        Task {
            // One that cannot be read leaves its turn to the next.
            let world = try? await demo.value
            guard !demo.isCancelled, let title, let hero, let stage else { return }

            guard let world else {
                title.skipDemo()
                return
            }
            guard title.startDemo() else { return }

            remember()
            show(world, hero: hero, stage: stage)
        }
    }

    private func dropDemo() {
        demo?.cancel()
        demo = nil
    }

    /// The recording goes on in another map.
    private func continueDemo(in location: Location, with story: StorySave) {
        guard let library, let hero, let stage, let departed = game?.world else { return }

        let language = options.language

        loading = true
        Task {
            do {
                let world = try await Task.detached(priority: .userInitiated) {
                    var world = try await Self.load(
                        library, location, combat: false, arrival: story, language: language)
                    world.fadeIn()
                    world.continueDemo(of: departed)
                    return world
                }.value
                loading = false
                show(world, hero: hero, stage: stage)
            } catch {
                loading = false
                self.error = error.localizedDescription
                openTitle()
            }
        }
    }

    // MARK: - Settings

    /// The game waits behind the menu.
    func openQuickMenu() {
        guard quickMenu == nil, isReady, let titleAssets else { return }

        // Any button ends a demo.
        if showsDemo { openTitle() }
        suspensions.insert(.quickMenu)
        quickMenu = QuickMenuSession(
            QuickMenu(quickSections, recent: recentSettings), font: titleAssets.font, pad: gamepad.state)
    }

    func closeQuickMenu() {
        quickMenu = nil
        suspensions.remove(.quickMenu)
    }

    func changeOptions(_ change: (inout GameOptions) -> Void) {
        var options = options
        change(&options)
        game?.updateOptions(options)
        title?.updateOptions(options)
    }

    /// Tells the options what the pages of SHR show now.
    func showSettings() {
        quickMenu?.update(quickSections)
        let pages = settingsPages.map(\.page)
        game?.world.updateSettings(pages)
        title?.updateSettings(pages)
    }

    private func applyGraphics() {
        guard let game else { return }

        game.prefersFineMenus = prefersFineMenus
        do { try game.setGraphics(game.stage.settings(for: graphics)) } catch {
            self.error = error.localizedDescription
        }
    }

    private func keepOptions(since old: GameOptions) {
        guard options != old else { return }

        write(options, forKey: Self.optionsKey)
        guard options.bindings != old.bindings else { return }

        // The buttons that the player gives out are those of the original.
        changePadMap(from: PadMap(padLayout, bindings: old.bindings))
        if padLayout != .original {
            padLayout = .original
            showSettings()
        }
    }

    private static func read<Value: Decodable>(forKey key: String, from defaults: UserDefaults) -> Value? {
        defaults.string(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: Data($0.utf8)) }
    }

    private func write(_ value: some Encodable, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }

        defaults.set(String(decoding: data, as: UTF8.self), forKey: key)
    }

    // MARK: - Memory

    /// Keeps what outlives a map.
    private func remember() {
        if let title {
            titleChoices = title.front.choices
            random = title.front.random
        }
        guard let game, !showsDemo else { return }

        random = game.world.sharedRandom
        seenTips = game.world.seenTips
        if !game.world.isPractice { autosave = game.world.autosave }
    }

    /// Another disc starts anew. The saved games stay.
    private func forgetGame() {
        game = nil
        title = nil
        autosave = nil
        titleChoices = TitleChoices()
    }

    private func keep(_ card: SaveCard) {
        saveCard = card
        guard isCardReadable else { return }

        do { try saveFile.write(card) } catch { self.error = error.localizedDescription }
    }

    /// Custom. The player has gone to a place without a story that leads there. After his death, CONTINUE brings Harry
    /// back to where he has started.
    private func visit(_ world: World, hero: CharacterModel, stage: Stage) {
        remember()
        if !world.isPractice {
            autosave = world.visitRecord
            game?.world.autosave = autosave
        }
        play(world, hero: hero, stage: stage)
    }

    private func play(_ incoming: World, hero: CharacterModel, stage: Stage) {
        remember()
        var world = incoming
        world.saveCard = saveCard
        world.autosave = autosave
        world.seenTips = seenTips
        world.options = options
        newGame = nil
        show(world, hero: hero, stage: stage)
        game?.padMap = padMap
        game?.movement = movement
        game?.lookStyle = lookStyle
        game?.gamepad = gamepad.state
    }

    /// Goes on with the world, as the original plays it. A demo needs nothing else.
    private func show(_ world: World, hero: CharacterModel, stage: Stage) {
        demo = nil
        game = LocationSession(
            world: world, hero: hero, stage: stage, after: game, soundStyle: soundStyle, isMuted: isMuted,
            onSoundFailure: { [weak self] in self?.error = $0.localizedDescription },
            onRequest: { [weak self] in self?.answer($0) })
        title = nil
        game?.isPaused = !suspensions.isEmpty
        game?.fieldOfView = fieldOfView
        if let status = world.combatStatus {
            practiceRules = status.rules
            game?.setUnlimitedAmmunition(hasUnlimitedAmmunition)
        }
        applyGraphics()
        showSettings()
    }

    private func tick(seconds: Double) {
        guard !loading else {
            loadingScreen?.countFrame()
            updateVibration()
            return
        }

        if resetButtons.update(gamepad.state.buttons, seconds: seconds), game?.world.canBeLeft == true {
            openTitle()
            return
        }
        game?.tick(seconds: seconds)
        updateVibration()
    }

    /// The controller only shakes in the hands of the player, and while the game goes on.
    private func updateVibration() {
        let isFelt = suspensions.isEmpty && device == .gamepad && !loading
        let motors = isFelt ? game?.world.motors ?? .off : .off
        gamepad.vibrate(heavy: Float(motors.large) / Float(MotorLevels.full), light: motors.isSmallOn ? 1 : 0)
    }

    /// Saves the frame shown when the command was chosen, however long the panel stays open.
    func export() {
        guard let stage, let game, !loading else { return }

        // Holds the frame until it is rendered, then keeps the game waiting for the panel.
        suspensions.insert(.panel)
        let name = game.map.location.title + ".png"
        Task {
            defer { suspensions.remove(.panel) }
            do {
                let png = try await stage.output.snapshot()
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.png]
                panel.nameFieldStringValue = name
                if panel.runModal() == .OK, let url = panel.url { try png.write(to: url) }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

extension Library {
    /// How Harry comes to a place that the player has chosen. Nil for one whose own story puts him there.
    fileprivate func visit(to location: Location) throws -> StorySave? {
        guard !location.hasOwnStory else { return nil }

        return try entrance(of: location.name).map { StorySave(visiting: $0) }
    }
}
