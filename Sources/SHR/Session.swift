import AppKit
import Mods
import SH1Assets
import Observation
import SH1Game
import SH1Rendering
import SHCore
import SHInput

/// Keep the same runtime when a new disc or location is loaded.
@MainActor @Observable
final class Session {
    /// Why the game is held. It runs only while no reason remains.
    private enum Suspension {
        case inactive, panel, player, settings
    }

    private static let padLayoutKey = "gamepadLayout"
    private static let movementKey = "movementStyle"
    private static let lookKey = "cameraLook"
    private static let soundKey = "soundStyle"

    private let defaults: UserDefaults
    private let isMuted: Bool
    private let saveFile: SaveFile
    /// The saved games of the player.
    @ObservationIgnored private var saveCard = SaveCard()
    /// Whether the card on the disk could be read. If not, nothing is written over it.
    @ObservationIgnored private var isCardReadable = true
    /// What the game has kept by itself, and the hints that the player has seen. Both last until the app ends.
    @ObservationIgnored private var autosave: SaveRecord?
    @ObservationIgnored private var seenTips = Set<Int>()
    @ObservationIgnored private var titleChoices = TitleChoices()
    @ObservationIgnored private var titleAssets: TitleAssets?
    /// The first map of a new game, which loads while its movie is on.
    @ObservationIgnored private var newGame: Task<World, any Error>?
    @ObservationIgnored private var resetButtons = ResetButtons()
    private var library: Library?
    private(set) var game: LocationSession?
    /// The logos, the main menu and what belongs to it. Nil while a game is on.
    private(set) var title: TitleSession?
    private(set) var loading = false
    var error: String?
    var showFPS = false
    /// Holds the game while the settings are open.
    var showsSettings = false {
        didSet {
            if showsSettings { suspensions.insert(.settings) } else { suspensions.remove(.settings) }
        }
    }
    let gamepad = GamepadMonitor()
    /// The device that the player used last. The HUD names its buttons.
    private(set) var device = InputDevice.keyboard
    /// Chosen by the player and kept between launches.
    var padLayout: PadLayout {
        didSet {
            // A button held during the change would never release its old action.
            for button in gamepad.state.buttons { release(button, in: oldValue) }
            game?.padLayout = padLayout
            defaults.set(padLayout.rawValue, forKey: Self.padLayoutKey)
        }
    }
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
    /// Set by the player. Other reasons to hold the game do not show here.
    var paused = false {
        didSet {
            if paused { suspensions.insert(.player) } else { suspensions.remove(.player) }
        }
    }
    private var stage: Stage?
    private var hero: CharacterModel?
    @ObservationIgnored private var suspensions = Set<Suspension>() {
        didSet {
            game?.isPaused = !suspensions.isEmpty
            title?.isPaused = !suspensions.isEmpty
        }
    }
    /// Whether there is a disc to play from, and nothing else is loading.
    var isReady: Bool { library != nil && !loading }

    init(defaults: UserDefaults = .standard, isMuted: Bool = false, saveFile: SaveFile = .user) {
        self.defaults = defaults
        self.isMuted = isMuted
        self.saveFile = saveFile
        padLayout = defaults.string(forKey: Self.padLayoutKey).flatMap(PadLayout.init) ?? .original
        movement = defaults.string(forKey: Self.movementKey).flatMap(MovementStyle.init) ?? .original
        lookStyle = defaults.string(forKey: Self.lookKey).flatMap(LookStyle.init) ?? .limited
        soundStyle = defaults.string(forKey: Self.soundKey).flatMap(SoundStyle.init) ?? .original
        gamepad.onChange = { [weak self] in self?.gamepadChanged(from: $0, to: $1) }
        do {
            saveCard = try saveFile.read()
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

    /// Whether a press has any effect now. While the player has the game paused, only pause does.
    func accepts(_ action: PlayerAction) -> Bool {
        if let title { return !loading && suspensions.isEmpty && title.accepts(action) }
        guard let game, !loading, suspensions.isSubset(of: [.player]) else { return false }

        if action == .pause { return !game.inCutscene }
        return !paused && game.accepts(action)
    }

    func press(_ action: PlayerAction, on device: InputDevice) {
        guard accepts(action) else { return }

        if self.device != device { self.device = device }
        if let title {
            title.input(action, down: true, from: device)
            return
        }
        guard action == .pause else {
            game?.input(action, down: true, from: device)
            return
        }

        // A controller has no other way out of a finished practice fight.
        if device == .gamepad, game?.combatStatus?.isOver == true {
            restart()
        } else {
            paused.toggle()
        }
    }

    func release(_ action: PlayerAction, on device: InputDevice) {
        game?.input(action, down: false, from: device)
        title?.input(action, down: false, from: device)
    }

    private func release(_ button: GamepadButton, in layout: PadLayout) {
        for action in layout.actions(for: button) { release(action, on: .gamepad) }
    }

    private func gamepadChanged(from previous: GamepadState, to current: GamepadState) {
        // A press can depend on where the stick is now.
        game?.gamepad = current
        title?.gamepad = current
        if showsSettings {
            // The controller has no other way out of the settings.
            if current.pressed(since: previous).contains(where: closesSettings) { showsSettings = false }
            return
        }

        for button in current.released(since: previous) { release(button, in: padLayout) }
        for button in current.pressed(since: previous) {
            // Skipping a scene must not go on to pause the game behind it.
            let actions = padLayout.actions(for: button).filter(accepts)
            guard let action = actions.first else { continue }

            press(action, on: .gamepad)
            // The original reads one button for things in reach and for an attack.
            if action == .interact, actions.contains(.attack) { press(.attack, on: .gamepad) }
        }

        if PlayerStick(tilt: current.leftStick).isEngaged && device != .gamepad { device = .gamepad }
    }

    private func closesSettings(_ button: GamepadButton) -> Bool {
        padLayout.actions(for: button).contains(.menu(.cancel))
    }

    // MARK: - Commands

    /// Leaves the game for the main menu.
    ///
    /// - Parameter boots: Whether the logos and the first movie come before it.
    func openTitle(boots: Bool = false) {
        guard let titleAssets, !loading else { return }

        game?.stopMoving()
        game?.isPaused = true
        remember()
        game = nil
        paused = false
        newGame?.cancel()
        newGame = nil
        let front = FrontEnd(boots: boots, choices: titleChoices, card: saveCard, autosave: autosave)
        let title = TitleSession(
            front, assets: titleAssets, isFine: LocationSession.prefersFineMenus, soundStyle: soundStyle,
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

        paused = false
        game?.openSavedGames()
    }

    func restart() {
        paused = false
        game?.reset()
    }

    /// Starts the practice encounter over, in the place where its opponents fight.
    func restartCombat(_ rules: CombatRules) {
        guard let game, game.controlling, game.combatStatus != nil else { return }

        let location = rules.opponents.location
        if location == game.map.location {
            game.reset(combatRules: rules)
        } else {
            select(location, combat: true, rules: rules)
        }
    }

    func choose() {
        suspensions.insert(.panel)
        defer { suspensions.remove(.panel) }

        let panel = NSOpenPanel()
        panel.message = "Open Silent Hill (Europe) • SLES-01514 • BIN or BIN.ECM"
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    /// - Parameter initial: Where the game starts. Nil for the logos and the main menu, or for the place of the
    ///   practice encounter.
    func open(_ url: URL, initial: Location? = nil, combat: Bool = false) {
        guard !loading else { return }

        let start = initial ?? (combat ? .opening : nil)
        game?.stopMoving()
        title?.isPaused = true
        loading = true
        Task {
            do {
                let (disc, hero, assets, world) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    var world: World?
                    if let start { world = try await Self.load(disc, start, combat: combat) }
                    return (disc, try disc.model("HERO"), try TitleAssets(disc), world)
                }.value
                let stage =
                    try self.stage
                    ?? Stage(mods: EnabledMods.street, rooms: EnabledMods.rooms) { [weak owner = self] seconds in
                        owner?.tick(seconds: seconds)
                    }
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
                    openTitle(boots: true)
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
    private nonisolated static func load(
        _ disc: Library, _ location: Location, combat: Bool, rules: CombatRules? = nil,
        difficulty: CombatDifficulty = .normal, arrival: StorySave? = nil
    ) async throws -> World {
        let practice = combat && (location == .opening || location.isArena)
        async let map = disc.map(location, loadStory: !practice, after: arrival?.flags ?? [])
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
        // The choice outlives the change of the place, as it does a restart.
        let unlimited = rules == nil ? nil : game?.combatStatus?.unlimited
        Task {
            defer { loading = false }
            do {
                let world = try await Task.detached(priority: .userInitiated) {
                    var world = try await Self.load(
                        library, location, combat: combat, rules: rules, arrival: arrival)
                    if fadesIn { world.fadeIn() }
                    return world
                }.value
                if arrival == nil {
                    visit(world, hero: hero, stage: stage)
                } else {
                    play(world, hero: hero, stage: stage)
                }
                if let unlimited { game?.setUnlimitedAmmunition(unlimited) }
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
        guard let location = record.location else {
            error = "This saved game is from a map that is not known."
            if title == nil { restart() } else { openTitle() }
            return
        }

        remember()
        game?.world.autosave = record
        autosave = record
        select(location, fadesIn: true, arrival: record.story)
    }

    private func answer(_ request: LocationRequest) {
        switch request {
        case .leave(let location, let story): select(location, fadesIn: true, arrival: story)
        case .save(let card): keep(card)
        case .load(let record): load(record)
        case .openSettings: showsSettings = true
        case .endGame:
            // MainMenu_SelectedOptionIdxReset
            titleChoices.entry = .resume
            openTitle()
        }
    }

    private func answer(_ request: TitleRequest) {
        switch request {
        case .prepare(let difficulty): prepareNewGame(difficulty)
        case .start(let difficulty): startNewGame(difficulty)
        case .load(let record): load(record)
        case .openSettings: showsSettings = true
        }
    }

    private func prepareNewGame(_ difficulty: CombatDifficulty) {
        guard let library else { return }

        newGame?.cancel()
        newGame = Task.detached(priority: .userInitiated) {
            var world = try await Self.load(library, .opening, combat: false, difficulty: difficulty)
            world.fadeIn()
            return world
        }
    }

    /// The first map, once its movie is over. It has had the time of the movie to load.
    private func startNewGame(_ difficulty: CombatDifficulty) {
        guard let hero, let stage else { return }

        if newGame == nil { prepareNewGame(difficulty) }
        guard let newGame else { return }

        loading = true
        Task {
            do {
                let world = try await newGame.value
                loading = false
                play(world, hero: hero, stage: stage)
            } catch {
                loading = false
                self.error = error.localizedDescription
                openTitle()
            }
        }
    }

    // MARK: - Memory

    /// Keeps what outlives a map.
    private func remember() {
        if let title { titleChoices = title.front.choices }
        guard let game else { return }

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
        newGame = nil
        game = LocationSession(
            world: world, hero: hero, stage: stage, after: game, soundStyle: soundStyle, isMuted: isMuted,
            onSoundFailure: { [weak self] in self?.error = $0.localizedDescription },
            onRequest: { [weak self] in self?.answer($0) })
        title = nil
        paused = false
        game?.padLayout = padLayout
        game?.movement = movement
        game?.lookStyle = lookStyle
        game?.gamepad = gamepad.state
        game?.isPaused = !suspensions.isEmpty
        do { try game?.restorePreset() } catch { self.error = error.localizedDescription }
    }

    private func tick(seconds: Double) {
        guard !loading else { return }

        if resetButtons.update(gamepad.state.buttons, seconds: seconds), game?.world.canBeLeft == true {
            openTitle()
            return
        }
        game?.tick(seconds: seconds)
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
