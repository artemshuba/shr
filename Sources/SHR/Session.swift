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
    private var library: Library?
    private(set) var game: LocationSession?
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
            for button in game?.gamepad.buttons ?? [] { release(button, in: oldValue) }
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
        didSet { game?.isPaused = !suspensions.isEmpty }
    }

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
        guard let game, !loading, suspensions.isSubset(of: [.player]) else { return false }

        if action == .pause { return !game.inCutscene }
        return !paused && game.accepts(action)
    }

    func press(_ action: PlayerAction, on device: InputDevice) {
        guard accepts(action) else { return }

        if self.device != device { self.device = device }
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
    }

    private func release(_ button: GamepadButton, in layout: PadLayout) {
        for action in layout.actions(for: button) { release(action, on: .gamepad) }
    }

    private func gamepadChanged(from previous: GamepadState, to current: GamepadState) {
        // A press can depend on where the stick is now.
        game?.gamepad = current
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

    /// - Parameter rules: The settings of the practice encounter.
    func open(_ url: URL, initial: Location = .opening, combat: Bool = false, rules: CombatRules? = nil) {
        guard !loading else { return }
        game?.stopMoving()
        loading = true
        Task {
            do {
                let (disc, hero, world) = try await Task.detached(priority: .userInitiated) {
                    let disc = try Library(url: url)
                    let world = try await Self.load(disc, initial, combat: combat, rules: rules)
                    return (disc, try disc.model("HERO"), world)
                }.value
                let stage =
                    try self.stage
                    ?? Stage(mods: EnabledMods.street, rooms: EnabledMods.rooms) { [weak owner = self] seconds in
                        owner?.tick(seconds: seconds)
                    }
                self.stage = stage
                library = disc
                self.hero = hero
                play(world, hero: hero, stage: stage)
                defaults.set(url.path, forKey: "lastDisc")
                loading = false
            } catch {
                loading = false
                self.error = error.localizedDescription
            }
        }
    }

    /// - Parameters:
    ///   - rules: The settings of the practice encounter.
    ///   - arrival: What Harry brings from the location before this one.
    private nonisolated static func load(
        _ disc: Library, _ location: Location, combat: Bool, rules: CombatRules? = nil, arrival: StorySave? = nil
    ) async throws -> World {
        let practice = combat && (location == .opening || location.isArena)
        async let map = disc.map(location, loadStory: !practice, after: arrival?.flags ?? [])
        // The story of the opening ends in a nightmare with enemies, and Harry walks among them in the later maps.
        async let combatAssets = CombatAssets(disc)
        let start = try arrival ?? (practice ? nil : disc.visit(to: location))
        return try await World(
            map: map, combatAssets: combatAssets, isPractice: practice, rules: rules, arrival: start)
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
                play(world, hero: hero, stage: stage)
                if let unlimited { game?.setUnlimitedAmmunition(unlimited) }
            } catch { self.error = error.localizedDescription }
        }
    }

    /// The game goes on from a save.
    private func load(_ record: SaveRecord) {
        guard let location = record.location else {
            error = "This saved game is from a map that is not known."
            restart()
            return
        }

        select(location, fadesIn: true, arrival: record.story)
    }

    private func answer(_ request: LocationRequest) {
        switch request {
        case .leave(let location, let story): select(location, fadesIn: true, arrival: story)
        case .save(let card): keep(card)
        case .load(let record): load(record)
        case .openSettings: showsSettings = true
        }
    }

    private func keep(_ card: SaveCard) {
        saveCard = card
        guard isCardReadable else { return }

        do { try saveFile.write(card) } catch { self.error = error.localizedDescription }
    }

    private func play(_ incoming: World, hero: CharacterModel, stage: Stage) {
        var world = incoming
        world.saveCard = saveCard
        game = LocationSession(
            world: world, hero: hero, stage: stage, after: game, soundStyle: soundStyle, isMuted: isMuted,
            onSoundFailure: { [weak self] in self?.error = $0.localizedDescription },
            onRequest: { [weak self] in self?.answer($0) })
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
