import SHRendering
import SHCore
import SH1Assets
import Observation
import SH1Game
import SH1Rendering
import CoreGraphics
import Foundation

@MainActor @Observable
final class LocationSession {
    private static let presetKey = "graphicsPreset"

    let stage: Stage
    let map: MapScene
    private let hero: CharacterModel
    private let sound: SoundOutput
    private let storyAudio: StoryAudio
    private let combatAudio: CombatAudio
    @ObservationIgnored private var movieFrames = [CGImage]()
    @ObservationIgnored private var movieTask: Task<Void, Never>?
    @ObservationIgnored private var displayedFrame: Int?
    private(set) var movieImage: CGImage?
    @ObservationIgnored private var movieError: String?
    // Only publish changes needed by the menus, input and subtitles.
    @ObservationIgnored private var world: World
    @ObservationIgnored private var gate = UpdateGate()
    @ObservationIgnored var running = false
    private(set) var controlling: Bool
    private(set) var combatStatus: CombatStatus?
    private(set) var keys = Set<Control>()
    private(set) var graphics = GraphicsSettings()
    private(set) var inCutscene = false
    private(set) var blackOpacity = 0.0
    private(set) var borderOpacity = 0.0
    private(set) var subtitle: String?
    private(set) var subtitleImage: CGImage?
    /// Set by the host while the game is not in front. The view still redraws the
    /// last frame, but neither the simulation nor its sounds advance.
    @ObservationIgnored var isPaused = false {
        didSet {
            guard isPaused != oldValue else { return }

            if isPaused {
                stopMoving()
                combatAudio.pauseMotor()
            }
            gate.isPaused = isPaused
            sound.isPaused = isPaused
        }
    }
    var continuous: Bool { controlling || !keys.isEmpty || graphics.fog == .layered }

    /// The preset that matches every current option, if any.
    var preset: GraphicsPreset? { GraphicsPreset.allCases.first { stage.settings(for: $0) == graphics } }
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
        if settings.overcastSky != graphics.overcastSky {
            try stage.setOvercastSky(settings.overcastSky)
            graphics.overcastSky = settings.overcastSky
        }
        for name in stage.surfaceNames where settings[surface: name] != graphics[surface: name] {
            stage.setSurfaceMode(settings[surface: name], for: name)
            graphics[surface: name] = settings[surface: name]
        }
        if settings.surfaceImpacts != graphics.surfaceImpacts {
            try stage.setSurfaceImpacts(settings.surfaceImpacts, combat: world.combat)
            graphics.surfaceImpacts = settings.surfaceImpacts
        }
        if settings.litter != graphics.litter {
            try stage.setLitter(settings.litter)
            graphics.litter = settings.litter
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
        world: World, hero: CharacterModel, stage: Stage,
        onSoundFailure: @escaping (SoundFailure) -> Void
    ) {
        self.world = world
        self.hero = hero
        self.stage = stage
        map = world.map
        sound = SoundOutput(onFailure: onSoundFailure)
        storyAudio = StoryAudio(map: world.map, output: sound)
        combatAudio = CombatAudio(output: sound)
        controlling = world.controlling
        fov = world.defaultFOV
        let materials =
            map.location == .opening
            ? SHRApp.projectRoots.lazy.map { $0.appending(path: "Art/Street/Local") }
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
                storyAudio.pauseForMovie()
            }
            if movieFrames.indices.contains(frame), displayedFrame != frame {
                movieImage = movieFrames[frame]
                displayedFrame = frame
            }
        } else if displayedFrame != nil {
            movieImage = nil
            displayedFrame = nil
            discardMovie()
            if world.openingAmbience { storyAudio.playAmbience() }
        }
    }

    private func discardMovie() {
        movieTask?.cancel()
        movieTask = nil
        movieFrames.removeAll()
    }

    func reset(combatRules: CombatRules? = nil) {
        stopMoving()
        if controlling { storyAudio.rewind() }
        storyAudio.stopVoice()
        combatAudio.stop()
        world.reset(combatRules: combatRules)
        combatStatus = world.combat?.status
        if controlling && world.openingAmbience { storyAudio.playAmbience() }
        fov = world.defaultFOV
        gate.restart()
        render()
        if controlling { prepareMovie() }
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
        world.look(horizontal: horizontal, vertical: vertical)
        render()
    }

    func key(_ key: Control, down: Bool) {
        guard !inCutscene else { return }
        if down {
            if keys.isEmpty && !controlling { gate.restart() }
            keys.insert(key)
        } else {
            keys.remove(key)
        }
    }

    func setUnlimitedAmmunition(_ enabled: Bool) {
        world.setUnlimitedAmmunition(enabled)
        combatStatus = world.combat?.status
    }

    func combatKey(_ key: CombatKey, down: Bool) {
        world.combatKey(key, down: down)
    }

    func stopMoving() {
        keys.removeAll()
        running = false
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
        let wasPlaying = world.openingAmbience
        world.advance(seconds: seconds, controls: keys, running: running)
        if let combat = world.combat, let assets = world.combatAssets {
            combatAudio.play(combat, assets: assets)
        }
        storyAudio.play(world, ambienceWasPlaying: wasPlaying)
        render()
    }

    func render() {
        presentMovie()
        let status = world.combat?.status
        if combatStatus != status { combatStatus = status }
        if blackOpacity != world.blackOpacity { blackOpacity = world.blackOpacity }
        if borderOpacity != world.borderOpacity { borderOpacity = world.borderOpacity }
        let playing = world.inCutscene
        if playing != inCutscene {
            stopMoving()
            storyAudio.stopSteps()
            inCutscene = playing
        }
        let line = world.subtitle
        if subtitle != line {
            subtitle = line
            subtitleImage = line.flatMap(makeSubtitle)
        }
        guard world.movieFrame == nil else { return }
        let frame = world.presentation
        stage.render(
            camera: frame.camera, fov: world.fieldOfView(gameplay: fov),
            player: frame.player, hero: hero, sceneTime: world.sceneTime, cheryl: world.cheryl, combat: world.combat)
    }

    private func makeSubtitle(_ line: String) -> CGImage? {
        guard let font = map.opening?.subtitleFont,
            let bitmap = SubtitleBitmap(line, font: font),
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
