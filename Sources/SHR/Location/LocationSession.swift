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
    private static let presetKey = "graphicsPreset"

    let stage: Stage
    let map: MapScene
    private let hero: CharacterModel
    private let sound: SoundOutput
    private let chip: ChipAudio?
    private let storyAudio: StoryAudio
    private let combatAudio: CombatAudio
    @ObservationIgnored private var movieFrames = [CGImage]()
    @ObservationIgnored private var movieTask: Task<Void, Never>?
    @ObservationIgnored private var displayedFrame: Int?
    private(set) var movieImage: CGImage?
    @ObservationIgnored private var movieError: String?
    /// Radians per second at full tilt. The original leaves the right stick unused.
    private static let lookRate = SIMD2<Float>(2.4, 1.4)
    private static let lookDeadZone: Float = 0.2
    /// A longer frame must not swing the camera around.
    private static let longestLook = 0.05
    /// How long a run outlasts the stick, in seconds. It can cross the center on its way to the other side.
    private static let runGrace = 0.2

    /// Called once when the story goes on in another location. The picture is black by then.
    private let onLeaving: (Location) -> Void
    @ObservationIgnored private var nextLocation: Location?

    // Only publish changes needed by the menus, input and subtitles.
    @ObservationIgnored private var world: World
    @ObservationIgnored private var gate = UpdateGate()
    @ObservationIgnored private var held = HeldInputs<InputDevice, PlayerAction>()
    /// The latest controller snapshot. Presses arrive through ``input(_:down:from:)``.
    @ObservationIgnored var gamepad = GamepadState() {
        didSet { gamepadChanged() }
    }
    @ObservationIgnored var padLayout = PadLayout.original {
        didSet {
            world.assist.promptGait = padLayout == .modern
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
    /// The options to return to after the night, which has only the original look.
    private var dayGraphics: GraphicsSettings?
    private(set) var inCutscene = false
    private(set) var blackOpacity = 0.0
    private(set) var borderOpacity = 0.0
    private(set) var isFramed = false
    private(set) var subtitle: String?
    private(set) var subtitleImage: CGImage?
    @ObservationIgnored private var subtitleLength = 0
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
    var isRunning: Bool { held.contains(.run) || runningOn }
    var continuous: Bool { controlling || !keys.isEmpty || usesGamepad || graphics.fog == .layered }

    /// The preset that matches every current option, if any.
    var preset: GraphicsPreset? { GraphicsPreset.allCases.first { stage.settings(for: $0) == graphics } }
    /// The night has only the original look.
    var canChangeGraphics: Bool { dayGraphics == nil }
    /// Some locations have no enhancements to choose.
    var hasPresets: Bool { stage.settings(for: .original) != stage.settings(for: .enhanced) }

    /// Applies the options in turn. After an error, ``graphics`` tells which of them took effect.
    func setGraphics(_ settings: GraphicsSettings) throws {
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
        for name in stage.surfaceNames where settings[surface: name] != graphics[surface: name] {
            stage.setSurfaceLook(settings[surface: name], for: name)
            graphics[surface: name] = settings[surface: name]
        }
        for title in stage.modTitles where settings[mod: title] != graphics[mod: title] {
            try stage.setMod(title, enabled: settings[mod: title])
            graphics[mod: title] = settings[mod: title]
        }
        if settings.enhancedTextures != graphics.enhancedTextures {
            stage.setEnhancedTextures(settings.enhancedTextures)
            graphics.enhancedTextures = settings.enhancedTextures
        }
    }

    /// Chooses every option at once, here and in the locations and launches to come.
    func setPreset(_ preset: GraphicsPreset) throws {
        UserDefaults.standard.set(preset.rawValue, forKey: Self.presetKey)
        try setGraphics(stage.settings(for: preset))
    }

    /// Applies the preset chosen last. Without one, a location keeps its own defaults.
    func restorePreset() throws {
        guard let name = UserDefaults.standard.string(forKey: Self.presetKey),
            let preset = GraphicsPreset(rawValue: name)
        else { return }
        try setGraphics(stage.settings(for: preset))
    }

    private(set) var fov: Float

    func adjustFOV(by delta: Float) {
        fov = min(90, max(35, fov + delta))
        render()
    }

    init(
        world: World, hero: CharacterModel, stage: Stage, isMuted: Bool = false,
        onSoundFailure: @escaping (SoundFailure) -> Void, onLeaving: @escaping (Location) -> Void
    ) {
        self.world = world
        self.onLeaving = onLeaving
        self.hero = hero
        self.stage = stage
        map = world.map
        sound = SoundOutput(isMuted: isMuted, onFailure: onSoundFailure)
        let chip = ChipAudio(map: world.map, output: sound)
        self.chip = chip
        storyAudio = StoryAudio(map: world.map, chip: chip, output: sound)
        combatAudio = CombatAudio(chip: chip)
        controlling = world.controlling
        fov = world.defaultFOV
        let materials =
            map.location == .opening
            // The art lives next to the game's folder, not in it.
            ? SHRApp.projectRoots.lazy.map { $0.deletingLastPathComponent().appending(path: "Art/Street/Local") }
                .first { FileManager.default.fileExists(atPath: $0.path) }
            : nil
        stage.install(world, materialDirectory: materials)
        if stage.hasEnhancedTextures {
            stage.setEnhancedTextures(true)
            graphics.enhancedTextures = true
        }
        if world.openingAmbience { storyAudio.playAmbience() }
        prepareMovie()
        render()
    }

    deinit { movieTask?.cancel() }

    // Decode the short, silent M2 clip while the player approaches the
    // intersection. Limit concurrency and release the pictures on return.
    private func prepareMovie() {
        guard let media = map.media, movieTask == nil, movieFrames.isEmpty else { return }
        movieError = nil
        movieTask = Task { [weak self] in
            do {
                let frames = try await Self.decodeMovie(media)
                guard !Task.isCancelled else { return }
                self?.movieFrames = frames
            } catch {
                guard !Task.isCancelled else { return }
                self?.movieError = error.localizedDescription
            }
            self?.movieTask = nil
        }
    }

    nonisolated private static func decodeMovie(_ media: OpeningMedia) async throws -> [CGImage] {
        try await withThrowingTaskGroup(of: (Int, CGImage).self) { group in
            var images = [CGImage?](repeating: nil, count: media.frames.count)
            for i in media.frames.indices {
                try Task.checkCancellation()
                if i >= 3, let (index, image) = try await group.next() { images[index] = image }
                group.addTask(priority: .utility) {
                    try Task.checkCancellation()
                    let rgba = try MDEC.decode(media.frames[i])
                    guard let provider = CGDataProvider(data: rgba as CFData),
                        let image = CGImage(
                            width: MDEC.width, height: MDEC.height,
                            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: MDEC.width * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                            provider: provider, decode: nil, shouldInterpolate: true,
                            intent: .defaultIntent)
                    else { throw CocoaError(.fileReadCorruptFile) }
                    return (i, image)
                }
            }
            for try await (index, image) in group { images[index] = image }
            return images.compactMap { $0 }
        }
    }

    private func presentMovie() {
        if let frame = world.movieFrame {
            if displayedFrame == nil {
                displayedFrame = -1  // A cold start may still be preparing the clip.
            }
            if movieFrames.indices.contains(frame), displayedFrame != frame {
                movieImage = movieFrames[frame]
                displayedFrame = frame
            }
        } else if displayedFrame != nil {
            movieImage = nil
            displayedFrame = nil
            discardMovie()
        }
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
        storyAudio.stopVoice()
        world.reset(combatRules: combatRules)
        combatStatus = world.combatStatus
        prepareNight()
        if controlling && world.openingAmbience { storyAudio.playAmbience() }
        fov = world.defaultFOV
        gate.restart()
        render()
        restoreDay()
        if controlling { prepareMovie() }
    }

    /// Before the first dark frame, while the street still has its day materials.
    private func prepareNight() {
        guard combatStatus?.flashlight != nil, dayGraphics == nil else { return }

        let settings = graphics
        do { try setGraphics(GraphicsSettings()) } catch { NSLog("Night keeps some options: %@", "\(error)") }
        dayGraphics = settings
    }

    /// After the first frame by day, which has brought the day materials back.
    private func restoreDay() {
        guard combatStatus?.flashlight == nil, let settings = dayGraphics else { return }

        dayGraphics = nil
        do { try setGraphics(settings) } catch { NSLog("Some options are lost after the night: %@", "\(error)") }
        render()
    }

    func controlHarry(_ enabled: Bool) {
        guard enabled != controlling else { return }
        stopMoving()
        storyAudio.stopVoice()
        combatAudio.stop()
        world.controlHarry(enabled)
        if world.spottedCheryl { discardMovie() }
        controlling = world.controlling
        fov = world.defaultFOV
        gate.restart()
        render()
    }

    func interact() {
        world.interact()
        render()
    }

    func skipCutscene() {
        stopMoving()
        storyAudio.stopVoice()
        world.skipCutscene()
        if world.spottedCheryl { discardMovie() }
        render()
    }

    func look(horizontal: Float, vertical: Float) {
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
        switch action {
        case .skip: inCutscene
        case .move(.farView): controlling
        case .move, .run: true
        case .toggleRun: !inCutscene
        case .interact: controlling && combatStatus == nil
        case .flashlight: controlling && combatStatus?.flashlight != nil
        case .attack, .aim, .reload, .select, .nextWeapon, .previousWeapon: controlling && combatStatus != nil
        case .pause: false
        }
    }

    /// Both devices meet here. An action held on one survives a release on the other.
    func input(_ action: PlayerAction, down: Bool, from device: InputDevice) {
        if down {
            guard !isPaused, accepts(action), !(inCutscene && action.isContinuous) else { return }
        }
        guard held.set(action, down: down, from: device) else { return }

        switch action {
        case .move:
            updateKeys()
            if down { steer(with: device) }
        case .run, .pause: break
        case .aim:
            if down { prepareAim(on: device) }
            world.combatKey(.aim, down: down)
        case .toggleRun:
            if down { runningOn = !runningOn && PlayerStick(tilt: gamepad.leftStick).sustainsRun(movement) }
        case .interact: if down { interact() }
        case .attack: world.combatKey(.attack, down: down)
        case .reload: world.combatKey(.reload, down: down)
        case .select(let weapon): world.combatKey(.select(weapon), down: down)
        case .nextWeapon: if down { world.cycleWeapon(by: 1) }
        case .previousWeapon: if down { world.cycleWeapon(by: -1) }
        case .flashlight: if down { world.toggleFlashlight() }
        case .skip: if down { skipCutscene() }
        }
    }

    /// The keyboard has no stick to switch targets with, so it keeps the original aim.
    private func prepareAim(on device: InputDevice) {
        world.assist.tracksTargets = padLayout == .modern && device == .gamepad
        if world.assist.tracksTargets { runningOn = false }
    }

    /// The keyboard keeps the original turning speed and camera, whatever the layout.
    private func steer(with device: InputDevice) {
        world.assist.steersFreely = padLayout == .modern && device == .gamepad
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
            || !padLayout.heldActions(in: gamepad).isEmpty
        guard used != usesGamepad else { return }

        if !continuous { gate.restart() }
        usesGamepad = used
    }

    /// Reads held buttons as levels, as the original does. A direction held through
    /// a cutscene or a pause moves Harry again without a new press.
    private func readGamepad(seconds: Double) {
        guard !inCutscene else { return }

        runGap = PlayerStick(tilt: gamepad.leftStick).sustainsRun(movement) ? 0 : runGap + seconds
        if runGap > Self.runGrace { runningOn = false }

        let pressed = padLayout.heldActions(in: gamepad)
        for action in padLayout.continuousActions {
            input(action, down: pressed.contains(action), from: .gamepad)
        }

        let side = flick.update(gamepad.rightStick)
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

    func stopMoving() {
        held.removeAll()
        keys.removeAll()
        runningOn = false
        dragTilt = .zero
        world.stopCombatInput()
    }

    /// Called once per display update, also while ``isPaused``. Hold the simulation until
    /// the opening movie can present its first frame, then consume audio before drawing.
    func tick(seconds: Double) {
        guard continuous, gate.admitsUpdate() else { return }

        if world.movieFrame != nil && movieFrames.isEmpty {
            if let movieError {
                NSLog("Skipping damaged M2 movie: %@", movieError)
                skipCutscene()
            } else {
                presentMovie()
            }
            return
        }
        readGamepad(seconds: seconds)
        let wasPlaying = world.openingAmbience
        world.advance(
            seconds: seconds, controls: keys, stick: PlayerStick(tilt: gamepad.leftStick),
            running: isRunning)
        if !world.isSilenced, let combat = world.combat, let assets = world.combatAssets {
            combatAudio.play(combat, assets: assets)
        }
        storyAudio.play(world, ambienceWasPlaying: wasPlaying)
        render()
        if let next = world.nextLocation, nextLocation == nil {
            nextLocation = next
            onLeaving(next)
        }
    }

    func render() {
        presentMovie()
        let status = world.combatStatus
        if combatStatus != status { combatStatus = status }
        if blackOpacity != world.blackOpacity { blackOpacity = world.blackOpacity }
        if borderOpacity != world.borderOpacity { borderOpacity = world.borderOpacity }
        if isFramed != world.isFramed { isFramed = world.isFramed }
        let playing = world.inCutscene
        if playing != inCutscene {
            stopMoving()
            inCutscene = playing
        }
        let line = world.subtitle
        // Beyond the end of the page the length no longer matters.
        let length = min(world.subtitleLength, line?.utf8.count ?? 0)
        if subtitle != line || subtitleLength != length {
            subtitle = line
            subtitleLength = length
            subtitleImage = line.flatMap { makeSubtitle($0, length: length) }
        }
        guard world.movieFrame == nil else { return }
        let frame = world.presentation
        stage.render(
            camera: frame.camera, fov: world.fieldOfView(gameplay: fov),
            player: frame.player, hero: hero, sceneTime: world.sceneTime, cheryl: world.cheryl, combat: world.combat,
            weather: world.weather, darkness: world.darknessWeight, drops: world.raindrops, flakes: world.snowflakes,
            lighter: world.lighter, wheelchair: world.wheelchair, insects: world.insects.shown,
            hidesHarry: world.hidesHarry, hasChangedSector: world.hasChangedSector,
            lostLevels: world.lostLevels)
    }

    private func makeSubtitle(_ line: String, length: Int) -> CGImage? {
        guard let font = map.opening?.subtitleFont,
            let bitmap = SubtitleBitmap(line, font: font, length: length),
            let provider = CGDataProvider(data: Data(bitmap.rgba) as CFData)
        else { return nil }
        return CGImage(
            width: bitmap.width, height: bitmap.height, bitsPerComponent: 8,
            bitsPerPixel: 32, bytesPerRow: bitmap.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
