import SHRendering
import SHCore
import SH1Assets
import Observation
import SH1Game
import SH1Rendering
import CoreGraphics
import Foundation
import simd

@MainActor @Observable
final class LocationSession {
    let stage: Stage
    let map: MapScene
    private let hero: CharacterModel
    private let sound: SoundOutput
    private let chip: ChipAudio?
    private let storyAudio: StoryAudio
    private let combatAudio: CombatAudio
    private let voiceAudio: VoiceAudio
    /// Pictures that the clip needs before it starts, one second of them.
    private static let movieStore = StoryMedia.fps
    /// Nil for a picture that is still being decoded.
    @ObservationIgnored private var movieFrames = [CGImage?]()
    @ObservationIgnored private var movieTask: Task<Void, Never>?
    @ObservationIgnored private var displayedFrame: Int?
    /// Which of the map's movies ``movieFrames`` belong to.
    @ObservationIgnored private var movieNumber = 0
    private(set) var movieImage: CGImage?
    @ObservationIgnored private var movieError: String?
    /// Radians per second at full tilt. The original leaves the right stick unused.
    private static let lookRate = SIMD2<Float>(2.4, 1.4)
    private static let lookDeadZone: Float = 0.2
    /// A longer frame must not swing the camera around.
    private static let longestLook = 0.05
    /// How long a run outlasts the stick, in seconds. It can cross the center on its way to the other side.
    private static let runGrace = 0.2

    /// SysState_GameOver_Update draws these words. The text of the game shows the line as a blank.
    private static let gameOverText = "GAME_OVER"
    /// The paper map keeps 11 of 16 parts of its light under the question.
    private static let mapShade = 5.0 / 16

    /// Called for everything that only the host can do.
    private let onRequest: (LocationRequest) -> Void
    /// The options that the host knows.
    @ObservationIgnored private var options = GameOptions()
    /// Whether the host has been asked to go on in another world.
    @ObservationIgnored private var isLeaving = false

    // Only publish changes needed by the menus, input and subtitles.
    @ObservationIgnored var world: World
    @ObservationIgnored private var gate = UpdateGate()
    @ObservationIgnored private var held = HeldInputs<InputDevice, PlayerAction>()
    /// The latest controller snapshot. Presses arrive through ``input(_:down:from:)``.
    @ObservationIgnored var gamepad = GamepadState() {
        didSet { gamepadChanged() }
    }
    @ObservationIgnored var padMap = PadMap(.original) {
        didSet {
            world.assist.promptGait = padMap.layout == .modern
            world.assist.steersFreely = false
        }
    }
    /// The right stick picks another target while a modern lock holds one.
    @ObservationIgnored private var flick = StickFlick()
    @ObservationIgnored var lookStyle = LookStyle.limited {
        didSet { world.lookStyle = lookStyle }
    }
    var glance: SIMD2<Float> { world.glance }
    var steersFreely: Bool { world.assist.steersFreely }
    var isTargetLocked: Bool { world.combat?.isTargetLocked == true }
    /// How far the mouse has dragged a limited look, -1...1. It ends with the drag.
    @ObservationIgnored private var dragTilt = SIMD2<Float>.zero
    @ObservationIgnored var movement = MovementStyle.original {
        didSet { world.movement = movement }
    }
    /// Set by ``PlayerAction/toggleRun`` while the stick keeps the run going.
    @ObservationIgnored private var runningOn = false
    /// Seconds since the stick last kept the run going.
    @ObservationIgnored private var runGap = 0.0
    /// Keeps the free camera updating while a stick is tilted.
    private var usesGamepad = false
    private(set) var controlling: Bool
    private(set) var combatStatus: CombatStatus?
    private(set) var keys = Set<Control>()
    private(set) var graphics = GraphicsSettings()
    private(set) var inCutscene = false
    private(set) var blackOpacity = 0.0
    private(set) var whiteOpacity = 0.0
    private(set) var borderOpacity = 0.0
    private(set) var isFramed = false
    private(set) var subtitle: String?
    private(set) var subtitleImage: CGImage?
    @ObservationIgnored private var subtitleLength = 0
    /// The answers under a question.
    private(set) var choiceImage: CGImage?
    /// The row of the original's picture that the first answer starts in.
    var choiceRow: Int { choice?.row ?? 0 }
    @ObservationIgnored private var choice: StoryChoice?
    /// What covers the room. Nil while it shows.
    private(set) var screen: StoryScreen?
    private(set) var cursor: StoryCursor?
    /// The word of a pause. Nil while it is out of sight.
    private(set) var pauseImage: CGImage?
    /// The picture that ``screen`` shows.
    @ObservationIgnored private var shownPicture: StoryPicture?
    /// The picture of the names that shows now, by its number.
    @ObservationIgnored private var shownStaffClock: Int?
    @ObservationIgnored private var gameOverPicture: GameOverPicture?
    @ObservationIgnored private let menuPainter: MenuPainter?
    @ObservationIgnored private let scenePainter: ScenePainter?
    /// Draws the names of the people who have made the game while they roll.
    @ObservationIgnored private var staffRollPainter: StaffRollPainter?
    /// Whether a menu has stopped the game.
    @ObservationIgnored private var inMenu = false
    /// Whether a menu has the picture to itself.
    private(set) var showsMenu = false
    /// Set by the host while the game is not in front. The view still redraws the
    /// last frame, but neither the simulation nor its sounds advance.
    @ObservationIgnored var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }

            if isPaused { stopMoving() }
            gate.isPaused = isPaused
            sound.isPaused = isPaused
            chip?.isPaused = isPaused
        }
    }
    @ObservationIgnored var soundStyle: SoundStyle {
        didSet { chip?.style = soundStyle }
    }
    var isRunning: Bool { held.contains(.run) || runningOn }
    var continuous: Bool { controlling || !keys.isEmpty || usesGamepad || graphics.fog == .layered }

    /// The preset that matches every current option, if any.
    var preset: GraphicsPreset? { GraphicsPreset.allCases.first { stage.settings(for: $0) == graphics } }
    /// Some locations have no enhancements to choose.
    var hasPresets: Bool { stage.settings(for: .original) != stage.settings(for: .enhanced) }

    /// Whether the player wants more pixels in the menus than the original has, where the graphics cannot change.
    @ObservationIgnored var prefersFineMenus = true
    private var hasFineMenus: Bool { hasPresets ? preset != .original : prefersFineMenus }

    /// Applies the options in turn. After an error, ``graphics`` tells which of them took effect.
    func setGraphics(_ settings: GraphicsSettings) throws {
        guard settings != graphics else { return }

        // A paused game draws no frame of its own, and some options empty the scene until the next one.
        defer { render() }

        if settings.fog != graphics.fog {
            try stage.setFog(settings.fog)
            graphics.fog = settings.fog
        }
        if settings.lighting != graphics.lighting {
            try stage.setLighting(settings.lighting)
            graphics.lighting = settings.lighting
        }
        if settings.shadows != graphics.shadows {
            stage.setShadows(settings.shadows)
            graphics.shadows = settings.shadows
        }
        let changed = stage.modIDs.filter { settings[mod: $0] != graphics[mod: $0] }
        for id in changed {
            try stage.setMod(id, enabled: settings[mod: id])
            graphics[mod: id] = settings[mod: id]
        }
        for name in stage.surfaceNames {
            // A switch gives its surfaces their usual looks, and the player can have chosen others.
            let isReset = stage.mod(ofSurface: name).map(changed.contains) ?? false
            guard isReset || settings[surface: name] != graphics[surface: name] else { continue }

            stage.setSurfaceLook(settings[surface: name], for: name)
            graphics[surface: name] = settings[surface: name]
        }
    }

    /// Builds the location anew where the game stands, for new pictures. All graphics are off afterwards.
    func rebuildStage() {
        stage.install(world)
        graphics = GraphicsSettings()
        render()
    }

    /// Degrees. Nil for the view of the original.
    var fieldOfView: Float? {
        didSet {
            if fieldOfView != oldValue { render() }
        }
    }
    var fov: Float { fieldOfView ?? world.defaultFOV }

    init(
        world: World, hero: CharacterModel, stage: Stage, after last: LocationSession? = nil,
        soundStyle: SoundStyle = .original, isMuted: Bool = false,
        onSoundFailure: @escaping (SoundFailure) -> Void, onRequest: @escaping (LocationRequest) -> Void
    ) {
        self.world = world
        // What shakes on the way out of a map goes on in the next one.
        if let last, last.world.nextLocation != nil { self.world.vibration = last.world.vibration }
        self.onRequest = onRequest
        menuPainter = world.map.menus.map(MenuPainter.init)
        scenePainter = world.map.story.map { ScenePainter($0, assets: world.map.menus) }
        self.hero = hero
        self.stage = stage
        map = world.map
        sound = SoundOutput(isMuted: isMuted, onFailure: onSoundFailure)
        self.soundStyle = soundStyle
        let chip = ChipAudio(
            map: world.map, mix: world.musicMix, after: last?.chip, style: soundStyle, output: sound)
        self.chip = chip
        storyAudio = StoryAudio(map: world.map, chip: chip, output: sound)
        combatAudio = CombatAudio(chip: chip)
        voiceAudio = VoiceAudio(map: world.map, chip: chip, output: sound)
        controlling = world.controlling
        stage.install(world)
        options = world.options
        chip?.levels = world.isDemo ? .demo(options) : SoundLevels(options)
        if world.openingAmbience { storyAudio.playAmbience() }
        prepareMovie()
        render()
    }

    deinit { movieTask?.cancel() }

    // MARK: - Movie

    // Decode the clip while the player approaches it, and release the pictures afterwards.
    private func prepareMovie() {
        guard let media = world.movie, movieTask == nil, movieFrames.isEmpty else { return }

        movieError = nil
        movieFrames = Array(repeating: nil, count: media.frames.count)
        movieTask = Task { [weak self] in
            do {
                for try await picture in MoviePictures.decode(media) {
                    // One more picture can arrive after `discardMovie` has emptied the store.
                    guard !Task.isCancelled else { return }

                    self?.movieFrames[picture.index] = picture.image
                }
            } catch {
                guard !Task.isCancelled else { return }

                self?.movieError = error.localizedDescription
            }
            guard !Task.isCancelled else { return }

            self?.movieTask = nil
        }
    }

    /// One movie can follow another at once.
    private func changeMovie() {
        guard movieNumber != world.movieNumber else { return }

        movieNumber = world.movieNumber
        closeMovie()
        prepareMovie()
    }

    private func closeMovie() {
        if displayedFrame != nil { storyAudio.stopMovie() }
        movieImage = nil
        displayedFrame = nil
        discardMovie()
    }

    /// Whether the clip can go on. It starts with some pictures in store, so that its sound never has to wait.
    private func isMovieReady(at frame: Int) -> Bool {
        let last = min(frame == 0 ? Self.movieStore : frame, movieFrames.count - 1)
        guard movieFrames.indices.contains(last) else { return false }

        return movieFrames[frame...last].allSatisfy { $0 != nil }
    }

    private func presentMovie() {
        changeMovie()
        guard let frame = world.movieFrame else {
            if displayedFrame != nil { closeMovie() }
            return
        }

        if displayedFrame == nil {
            // A cold start may still be preparing the clip, and that of a row has just come from the disc.
            prepareMovie()
            displayedFrame = -1
        }
        guard displayedFrame != frame, isMovieReady(at: frame) else { return }

        if displayedFrame == -1, let media = world.movie { storyAudio.play(media) }
        movieImage = movieFrames[frame]
        displayedFrame = frame
    }

    private func discardMovie() {
        movieTask?.cancel()
        movieTask = nil
        movieFrames.removeAll()
    }

    func reset(combatRules: CombatRules? = nil) {
        stopMoving()
        combatAudio.stop()
        if controlling { storyAudio.stop() }
        voiceAudio.stop()
        world.reset(combatRules: combatRules)
        combatStatus = world.combatStatus
        if controlling && world.openingAmbience { storyAudio.playAmbience() }
        gate.restart()
        render()
        if controlling { prepareMovie() }
    }

    func controlHarry(_ enabled: Bool) {
        guard enabled != controlling, !world.isDemo else { return }

        stopMoving()
        voiceAudio.stop()
        combatAudio.stop()
        world.controlHarry(enabled)
        if world.spottedCheryl { discardMovie() }
        controlling = world.controlling
        gate.restart()
        render()
    }

    func interact() {
        world.interact()
        render()
    }

    func skipCutscene() {
        stopMoving()
        if !world.endsVoices { voiceAudio.stop() }
        world.skipCutscene()
        if world.spottedCheryl { discardMovie() }
        render()
    }

    /// Shows the saved games over the game, if nothing else goes on.
    func openSavedGames() {
        guard world.canOpenSavedGames else { return }

        voiceAudio.stop()
        world.openSavedGames()
        render()
    }

    func look(horizontal: Float, vertical: Float) {
        guard !world.isDemo else { return }

        dragTilt = simd_clamp(dragTilt - SIMD2(horizontal, vertical), SIMD2(repeating: -1), SIMD2(repeating: 1))
        world.look(horizontal: horizontal, vertical: vertical)
        render()
    }

    func endLook() {
        dragTilt = .zero
    }

    // MARK: - Input

    /// Whether the action has a use right now, so that one button can serve several.
    func accepts(_ action: PlayerAction) -> Bool {
        guard !world.isDemo else { return false }

        if world.isPaused {
            return switch action {
            case .pause, .move, .run: true
            default: false
            }
        }
        if inMenu {
            return switch action {
            case .menu, .move: true
            default: false
            }
        }

        return switch action {
        case .menu(.inventory), .menu(.map): !inCutscene && world.hasMenus
        case .menu(.options): !controlling || !inCutscene && world.hasOptions
        case .menu: false
        case .skip: inCutscene
        case .accept: controlling && world.awaitsAnswer
        case .decline: world.awaitsAnswer
        case .move(.farView): controlling
        case .move, .run: true
        case .toggleRun: !inCutscene
        case .interact: controlling && combatStatus == nil && !world.awaitsAnswer
        case .flashlight: controlling && combatStatus?.flashlight != nil
        case .attack, .aim, .reload, .select, .nextWeapon, .previousWeapon:
            controlling && !inCutscene && world.canFight
        case .pause: !controlling || !inCutscene
        }
    }

    /// Whether a scene ignores what is held. A question and the menus take the directions.
    private var isLocked: Bool { inCutscene && !inMenu && !world.takesPresses }

    /// Both devices meet here. An action held on one survives a release on the other.
    func input(_ action: PlayerAction, down: Bool, from device: InputDevice) {
        if down {
            guard !isPaused, accepts(action), !isLocked || !action.isContinuous else { return }
        }
        // Skipping lets go of everything that is held, so this release counts for itself.
        if action == .skip && !down { world.skipKey(down: false) }
        guard held.set(action, down: down, from: device) else { return }
        // These buttons lead back from the free camera.
        guard controlling || action != .pause && action != .menu(.options) else {
            if down { controlHarry(true) }
            return
        }

        switch action {
        case .move:
            updateKeys()
            if down { steer(with: device) }
        case .run: break
        case .pause: world.menuKey(.pause, down: down)
        case .aim:
            if down { prepareAim(on: device) }
            world.combatKey(.aim, down: down)
        case .toggleRun:
            if down { runningOn = !runningOn && PlayerStick(tilt: gamepad.leftStick).sustainsRun(movement) }
        case .interact, .accept: if down { interact() }
        case .attack: world.combatKey(.attack, down: down)
        case .reload: world.combatKey(.reload, down: down)
        case .select(let weapon): world.combatKey(.select(weapon), down: down)
        case .nextWeapon: if down { world.cycleWeapon(by: 1) }
        case .previousWeapon: if down { world.cycleWeapon(by: -1) }
        case .flashlight: if down { world.toggleFlashlight() }
        case .skip:
            guard down else { break }

            skipCutscene()
            world.skipKey(down: true)
        case .decline: if down { world.decline() }
        case .menu(let button): world.menuKey(button, down: down)
        }
    }

    /// A button of the controller has gone down, whatever it does.
    func padPress(_ button: PadButton) {
        if inMenu { world.padPress(button) }
    }

    /// The keyboard has no stick to switch targets with, so it keeps the original aim.
    private func prepareAim(on device: InputDevice) {
        world.assist.tracksTargets = padMap.layout == .modern && device == .gamepad
        if world.assist.tracksTargets { runningOn = false }
    }

    /// The keyboard keeps the original turning speed and camera, whatever the layout.
    private func steer(with device: InputDevice) {
        world.assist.steersFreely = padMap.layout == .modern && device == .gamepad
    }

    private func updateKeys() {
        let moves = held.actions.compactMap { action -> Control? in
            if case .move(let control) = action { control } else { nil }
        }
        if !continuous && !moves.isEmpty { gate.restart() }
        keys = Set(moves)
    }

    private func gamepadChanged() {
        let stick = PlayerStick(tilt: gamepad.leftStick)
        if stick.isEngaged { steer(with: .gamepad) }

        let used =
            stick.isEngaged
            || gamepad.rightStick.pastDeadZone(Self.lookDeadZone) != .zero
            || !padMap.heldActions(in: gamepad).isEmpty
        guard used != usesGamepad else { return }

        if !continuous { gate.restart() }
        usesGamepad = used
    }

    /// Reads held buttons as levels, as the original does. A direction held through
    /// a cutscene or a pause moves Harry again without a new press.
    private func readGamepad(seconds: Double) {
        guard !isLocked else { return }

        runGap = PlayerStick(tilt: gamepad.leftStick).sustainsRun(movement) ? 0 : runGap + seconds
        if runGap > Self.runGrace { runningOn = false }

        let pressed = padMap.heldActions(in: gamepad)
        for action in padMap.continuousActions {
            input(action, down: pressed.contains(action), from: .gamepad)
        }

        let side = flick.update(gamepad.rightStick)
        // Nobody looks around behind a menu.
        guard !inMenu else { return }

        if isTargetLocked {
            if let side { world.switchTarget(toward: side) }
            world.glance = dragTilt
            return
        }

        let glance = CameraLook.tilt(rightStick: gamepad.rightStick)
        world.glance = glance == .zero ? dragTilt : glance
        guard !controlling || lookStyle == .free else { return }

        let tilt = gamepad.rightStick.pastDeadZone(Self.lookDeadZone)
        guard tilt != .zero else { return }

        // The mouse drags the scene, while the stick turns the view.
        let turn = -tilt * Self.lookRate * Float(min(seconds, Self.longestLook))
        world.look(horizontal: turn.x, vertical: turn.y)
    }

    func setUnlimitedAmmunition(_ enabled: Bool) {
        world.setUnlimitedAmmunition(enabled)
        combatStatus = world.combatStatus
    }

    /// The game stops for a menu, or goes on after it. What Harry walks with also moves through the menu.
    private func stopActing() {
        held.removeAll { action in
            switch action {
            case .move, .menu: false
            default: true
            }
        }
        runningOn = false
        dragTilt = .zero
        world.stopCombatInput()
    }

    func stopMoving() {
        held.removeAll()
        keys.removeAll()
        runningOn = false
        dragTilt = .zero
        world.stopCombatInput()
        world.releaseMenuKeys()
        world.skipKey(down: false)
    }

    /// Called once per display update, also while ``isPaused``. Hold the simulation until
    /// a movie can present its picture, then consume audio before drawing.
    func tick(seconds: Double) {
        guard continuous, gate.admitsUpdate() else { return }

        changeMovie()
        if let frame = world.movieFrame, !isMovieReady(at: frame) {
            if let movieError {
                NSLog("Skipping a damaged movie: %@", movieError)
                skipCutscene()
            } else {
                presentMovie()
            }
            return
        }
        readGamepad(seconds: seconds)
        let wasPlaying = world.openingAmbience
        world.wind = stage.wind
        world.advance(
            seconds: seconds, controls: keys, stick: PlayerStick(tilt: gamepad.leftStick),
            running: isRunning)
        if !world.isSilenced, let combat = world.combat, let assets = world.combatAssets {
            combatAudio.play(combat, assets: assets)
        }
        storyAudio.play(world, ambienceWasPlaying: wasPlaying)
        voiceAudio.play(world)
        render()
        askHost()
    }

    private func askHost() {
        if let card = world.savedCard { onRequest(.save(card)) }
        keepOptions()
        for request in world.settingsRequests { onRequest(.change(request)) }
        guard !isLeaving else { return }

        if world.isDemoOver {
            isLeaving = true
            onRequest(.endDemo)
        } else if let end = world.end {
            isLeaving = true
            onRequest(.endGame(end))
        } else if let next = world.nextLocation {
            isLeaving = true
            onRequest(.leave(next, world.departure))
        } else if let record = world.loadedGame {
            isLeaving = true
            onRequest(.load(record))
        }
    }

    /// The host has changed the options itself.
    func updateOptions(_ options: GameOptions) {
        world.updateOptions(options)
        render()
        keepOptions()
    }

    private func keepOptions() {
        guard options != world.options else { return }

        options = world.options
        chip?.levels = SoundLevels(options)
        onRequest(.keepOptions(options))
    }

    func render() {
        let frame = world.presentation
        chip?.master = world.masterVolume.level
        chip?.commit(camera: frame.camera)
        presentMovie()
        let status = world.combatStatus
        if combatStatus != status { combatStatus = status }
        if blackOpacity != world.blackOpacity { blackOpacity = world.blackOpacity }
        if whiteOpacity != world.whiteOpacity { whiteOpacity = world.whiteOpacity }
        if borderOpacity != world.borderOpacity { borderOpacity = world.borderOpacity }
        if isFramed != world.isFramed { isFramed = world.isFramed }
        updateControls()
        let line = world.subtitle
        // Beyond the end of the page the length no longer matters.
        let length = min(world.subtitleLength, line?.consoleBytes.count ?? 0)
        if subtitle != line || subtitleLength != length {
            subtitle = line
            subtitleLength = length
            subtitleImage = line.flatMap { makeText($0, length: length, colors: world.subtitleColors) }
        }
        updateChoice()
        updatePause()
        updateScreen()
        updateCursor()
        guard world.movieFrame == nil else { return }

        stage.screenLift = world.activeOptions.screenLift
        stage.render(
            camera: frame.camera, fov: world.fieldOfView(gameplay: fov),
            player: frame.player, hero: hero, sceneTime: world.sceneTime, cheryl: world.cheryl, combat: world.combat,
            weather: world.weather, darkness: world.darknessWeight, drops: world.raindrops, rainColor: world.rainColor,
            flakes: world.snowflakes, particles: world.particles, televisions: world.televisions,
            ground: world.paintedGround, shapes: world.screenShapes, heroKeys: world.heroKeys,
            snowCover: world.snowCover,
            snowSetback: world.snowSetback,
            figures: world.figures, prop: world.sceneItem, parts: world.parts,
            lighter: world.lighter,
            moving: world.movingParts, wheelchair: world.wheelchair, insects: world.insects.shown,
            shards: world.shards, closeUp: world.closeUp, pit: world.pit, objects: world.objects,
            day: world.mapLight.map { DayLight(preset: $0, sunlight: world.sunlight) },
            isIndoors: world.isIndoors,
            hidesHarry: world.hidesHarry, hidesWeapon: world.hidesWeapon, hidesFlare: world.hidesFlare,
            hasChangedSector: world.hasChangedSector, lostLevels: world.lostLevels, tint: world.tint,
            afterimage: world.afterimage, blackness: Float(world.blackOpacity),
            isSoft: world.isSoft,
            isFreeCamera: !world.controlling && !world.inCutscene)
    }

    /// A scene takes the controls away, and a menu only some of them.
    private func updateControls() {
        // A pause keeps what the player holds.
        let isPlaying = world.inCutscene && !world.isPaused, isInMenu = world.isMenuOpen && !world.isPaused
        guard isPlaying != inCutscene || isInMenu != inMenu else { return }

        if isInMenu != inMenu { stopActing() } else { stopMoving() }
        inCutscene = isPlaying
        inMenu = isInMenu
    }

    private func updateChoice() {
        let next = world.choice
        guard choice != next else { return }

        choice = next
        choiceImage = next.flatMap { choice in
            let colors = choice.answers.enumerated().flatMap { index, answer in
                // The break after the line has a color as well.
                Array(
                    repeating: index == choice.selection ? choice.color : .white, count: answer.consoleBytes.count + 1)
            }
            return makeText(choice.answers.joined(separator: "\n"), colors: colors, isCentered: false)
        }
    }

    private func updatePause() {
        let shows = world.pauseScreen?.showsText == true
        guard shows != (pauseImage != nil) else { return }

        pauseImage = shows ? makeText(PauseScreen.text, isCentered: false) : nil
    }

    private func updateCursor() {
        let place = world.isWorldHidden ? nil : world.cursor.map { CGSize(width: $0.x, height: $0.y) }
        guard place != cursor?.place else { return }

        let image = cursor?.image ?? map.story?.cursor.image
        cursor = place.flatMap { place in image.map { StoryCursor(image: $0, place: place) } }
    }

    /// - Returns: Whether a menu covers the room.
    private func updateMenu() -> Bool {
        let shows = world.isWorldHidden
        if showsMenu != shows { showsMenu = shows }
        guard shows, let menuPainter else {
            menuPainter?.forget()
            return false
        }

        shownPicture = nil
        gameOverPicture = nil
        if let picture = menuPainter.picture(of: world, isFine: hasFineMenus) {
            screen = StoryScreen(
                picture: CGImage.make(width: picture.width, height: picture.height, data: picture.rgba))
        }
        return true
    }

    /// - Returns: Whether the names of the people who have made the game cover the room.
    private func updateStaffRoll() -> Bool {
        guard let scene = world.staffRoll else {
            staffRollPainter = nil
            shownStaffClock = nil
            return false
        }
        guard shownStaffClock != scene.clock else { return true }

        shownStaffClock = scene.clock
        let painter = staffRollPainter ?? StaffRollPainter(scene.roll)
        staffRollPainter = painter
        let picture = painter.picture(of: scene)
        screen = StoryScreen(
            picture: CGImage.make(width: picture.width, height: picture.height, data: picture.rgba))
        return true
    }

    private func updateScreen() {
        guard !updateMenu(), !updateStaffRoll() else { return }

        let gameOver = world.gameOverPicture
        if gameOver == nil, let picture = world.picture {
            guard shownPicture != picture else { return }

            // Only the light of a picture changes while it shows.
            let isSame = shownPicture?.subject == picture.subject && shownPicture?.faces == picture.faces
            let image = isSame ? screen?.picture : load(picture)
            shownPicture = picture
            screen = StoryScreen(picture: image, shade: picture.shade)
            return
        }

        if shownPicture != nil { scenePainter?.forget() }
        shownPicture = nil
        if gameOver == nil && !world.showsPaperMap {
            if screen != nil { screen = nil }
            gameOverPicture = nil
            return
        }
        guard screen == nil || gameOverPicture != gameOver else { return }

        gameOverPicture = gameOver
        switch gameOver {
        case .words: screen = StoryScreen(words: makeText(Self.gameOverText, isCentered: false))
        case .tip(let index): screen = StoryScreen(picture: map.tips[index].image)
        case nil: screen = StoryScreen(picture: map.cafe?.townMap.image, shade: Self.mapShade)
        }
    }

    private func load(_ picture: StoryPicture) -> CGImage? {
        switch picture.subject {
        case .paperMap(let map): self.map.story?.paperMap(map)?.image
        case .file(let file) where picture.faces.isEmpty: map.story?.screen(file)?.image
        case .file, .blend, .map, .things:
            scenePainter?.picture(of: picture, isFine: hasFineMenus).flatMap {
                CGImage.make(width: $0.width, height: $0.height, data: $0.rgba)
            }
        }
    }

    private func makeText(
        _ text: String, length: Int = .max, colors: [TextColor] = [], isCentered: Bool = true
    ) -> CGImage? {
        guard let font = map.subtitleFont,
            let bitmap = SubtitleBitmap(text, font: font, length: length, colors: colors, isCentered: isCentered)
        else { return nil }

        return CGImage.make(width: bitmap.width, height: bitmap.height, rgba: bitmap.rgba)
    }
}

extension DiscPicture {
    fileprivate var image: CGImage? { CGImage.make(width: width, height: height, rgba: rgba) }
}

extension CGImage {
    fileprivate static func make(width: Int, height: Int, rgba: [UInt8]) -> CGImage? {
        make(width: width, height: height, data: Data(rgba))
    }

    static func make(width: Int, height: Int, data: Data) -> CGImage? {
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }

        return CGImage(
            width: width, height: height, bitsPerComponent: 8,
            bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
