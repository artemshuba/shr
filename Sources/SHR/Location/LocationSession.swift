import SHRendering
import SHCore
import SH1Assets
import Observation
import SH1Game
import SH1Rendering
import AVFAudio
import CoreGraphics
import Foundation

@MainActor @Observable
final class LocationSession {
    let stage: Stage
    let map: MapScene
    private let hero: CharacterModel
    private let footstep, ambience, alleySound: AVAudioPlayer?
    @ObservationIgnored private var harryStep: AVAudioPlayer?
    @ObservationIgnored private var voice: AVAudioPlayer?
    @ObservationIgnored private var movieFrames = [CGImage]()
    @ObservationIgnored private var movieTask: Task<Void, Never>?
    @ObservationIgnored private var displayedFrame: Int?
    private(set) var movieImage: CGImage?
    @ObservationIgnored private var movieError: String?
    // Only publish changes needed by the menus, input and subtitles.
    @ObservationIgnored private var world: World
    @ObservationIgnored private var firstTick = true
    @ObservationIgnored var running = false
    private(set) var controlling: Bool
    private(set) var combatStatus: CombatStatus?
    @ObservationIgnored private var motorAudio: MotorAudio?
    @ObservationIgnored private var spatialAudio: [(sample: CombatSound.Sample, player: AVAudioPlayer)] = []
    private(set) var keys = Set<Control>()
    var enhanced: Bool {
        didSet { stage.setEnhancedTextures(enhanced) }
    }
    private(set) var inCutscene = false
    private(set) var blackOpacity = 0.0
    private(set) var borderOpacity = 0.0
    private(set) var subtitle: String?
    private(set) var subtitleImage: CGImage?
    private(set) var fog = FogMode.original
    private(set) var lighting = LightingMode.original
    var continuous: Bool { controlling || !keys.isEmpty || fog == .layered }

    func setFog(_ mode: FogMode) throws {
        try stage.setFog(mode)
        fog = mode
    }

    func setLighting(_ mode: LightingMode) throws {
        try stage.setLighting(mode)
        lighting = mode
    }

    private(set) var fov: Float

    func adjustFOV(by delta: Float) {
        fov = min(90, max(35, fov + delta))
        render()
    }

    init(world: World, hero: CharacterModel, stage: Stage) {
        self.world = world
        self.hero = hero
        self.stage = stage
        map = world.map
        footstep = world.map.opening.flatMap { try? AVAudioPlayer(data: $0.footstep.wave) }
        alleySound = world.map.opening.flatMap { try? AVAudioPlayer(data: $0.alley.wave) }
        ambience = world.map.opening.flatMap { try? AVAudioPlayer(data: $0.ambience.wave) }
        ambience?.numberOfLoops = -1
        // Sd_SfxPlay at default SE volume, entry -20, Q8 attenuation 144.
        let level = 127 - 20
        ambience?.volume = Float(level - level * 144 / 255) / 127
        ambience?.prepareToPlay()
        footstep?.enableRate = true
        footstep?.prepareToPlay()
        controlling = world.controlling
        fov = world.defaultFOV
        stage.install(world)
        enhanced = stage.hasEnhancedTextures
        if enhanced { stage.setEnhancedTextures(true) }
        if world.openingAmbience { ambience?.play() }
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
                ambience?.pause()
                harryStep?.stop()
                footstep?.stop()
            }
            if movieFrames.indices.contains(frame), displayedFrame != frame {
                movieImage = movieFrames[frame]
                displayedFrame = frame
            }
        } else if displayedFrame != nil {
            movieImage = nil
            displayedFrame = nil
            discardMovie()
            if world.openingAmbience { ambience?.play() }
        }
    }

    private func discardMovie() {
        movieTask?.cancel()
        movieTask = nil
        movieFrames.removeAll()
    }

    func reset(combatRules: CombatRules? = nil) {
        stopMoving()
        if controlling {
            harryStep?.stop()
            alleySound?.stop()
            ambience?.stop()
            ambience?.currentTime = 0
        }
        voice?.stop()
        stopMotor()
        spatialAudio.removeAll()
        world.reset(combatRules: combatRules)
        combatStatus = world.combat?.status
        if controlling && world.openingAmbience { ambience?.play() }
        try? setFog(.original)
        fov = world.defaultFOV
        firstTick = true
        render()
        if controlling { prepareMovie() }
    }

    func controlHarry(_ enabled: Bool) {
        guard enabled != controlling else { return }
        stopMoving()
        voice?.stop()
        stopMotor()
        spatialAudio.removeAll()
        world.controlHarry(enabled)
        if world.spottedCheryl { discardMovie() }
        controlling = world.controlling
        fov = world.defaultFOV
        firstTick = true
        render()
    }

    func interact() {
        world.interact()
        render()
    }

    func skipCutscene() {
        stopMoving()
        voice?.stop()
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
            if keys.isEmpty && !controlling { firstTick = true }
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

    func stopMotor() {
        motorAudio?.stop()
        motorAudio = nil
    }

    private func updateMotor(_ combat: CombatScene, assets: CombatAssets) {
        let active = combat.gasVoices
        if let motorAudio, motorAudio.weapon != combat.weapon || active.isEmpty { stopMotor() }
        guard !active.isEmpty else { return }
        if motorAudio == nil { motorAudio = MotorAudio(combat.weapon, assets: assets) }
        motorAudio?.apply(active)
    }

    func stopMoving() {
        keys.removeAll()
        running = false
        world.stopCombatInput()
    }

    /// Called once per display update. Keep the simulation paused until the
    /// opening movie can present its first frame, then consume audio before drawing.
    func tick(seconds: Double) {
        guard continuous else { return }
        // On-demand mode can leave a stale delta spanning the entire pause.
        if firstTick {
            firstTick = false
            return
        }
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
            playCombatAudio(combat, assets: assets)
        }
        playStoryAudio(ambienceWasPlaying: wasPlaying)
        render()
    }

    // Consume cues in simulation order. A stop can cancel a voice that
    // started in an earlier simulation tick of the same display frame.
    private func playCombatAudio(_ combat: CombatScene, assets: CombatAssets) {
        updateMotor(combat, assets: assets)
        spatialAudio.removeAll { !$0.player.isPlaying }
        for event in combat.sounds {
            if case .stop(let cue) = event.sample {
                for channel in spatialAudio where channel.sample == .cue(cue) { channel.player.stop() }
                spatialAudio.removeAll { $0.sample == .cue(cue) }
                continue
            }
            let wave: Data? =
                switch event.sample {
                case .stop: nil
                case .cue(let cue): assets.cues[cue]?.wave(fine: event.mix.fine)
                case .attack(let weapon): assets[weapon].attack
                case .reload(let weapon): assets[weapon].reload
                case .empty(let weapon): assets[weapon].empty
                case .impact(let weapon): assets[weapon].impact
                }
            let mix = event.mix
            let peak = max(mix.left, mix.right)
            guard peak > 0, let wave, let sound = try? AVAudioPlayer(data: wave) else { continue }
            sound.pan = Float(mix.right - mix.left) / Float(peak)
            sound.volume = Float(peak) / 127
            sound.play()
            spatialAudio.append((event.sample, sound))
        }
    }

    private func playStoryAudio(ambienceWasPlaying: Bool) {
        if world.openingAmbience && !ambienceWasPlaying { ambience?.play() }
        if let cue = world.voiceCue, let media = map.media {
            voice = try? AVAudioPlayer(data: media.voices[cue])
            voice?.play()
        }
        if let pan = world.harryFootstepPan, let concrete = map.opening?.concrete {
            // Separate voice from Cheryl’s footsteps.
            let wave = concrete.concreteWave(pitch: .random(in: -16...15))
            harryStep = try? AVAudioPlayer(data: wave)
            // The camera is within the attenuation cap during OPEN.
            harryStep?.volume = 0.25 * 2
            harryStep?.pan = pan
            harryStep?.play()
        }
        if let pan = world.alleySoundPan, let alleySound {
            alleySound.pan = pan
            alleySound.volume = 0.5
            alleySound.currentTime = 0
            alleySound.play()
        }
        if let pan = world.footstepPan, let footstep {
            footstep.pan = pan
            footstep.volume = .random(in: 0.32...0.44)
            footstep.rate = .random(in: 0.97...1.03)
            footstep.currentTime = 0
            footstep.play()
        }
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
            harryStep?.stop()
            footstep?.stop()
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

/// A gas tool owns a small, fixed graph while its motor is live.
/// Keep the play heads through contact fades. Only the drill run
/// tone changes speed, together with pitch, when power runs out.
@MainActor private final class MotorAudio {
    let weapon: Weapon
    private let engine = AVAudioEngine()
    private var voices: [GasVoice.Channel: Loop] = [:]

    private struct Loop {
        let player: AVAudioPlayerNode
        let speed: AVAudioUnitVarispeed?
        let buffer: AVAudioPCMBuffer

        init?(_ channel: GasVoice.Channel, tone: MapSound, engine: AVAudioEngine) throws {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(tone.sampleRate), channels: 1),
                let data = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(tone.samples.count)),
                let dst = data.floatChannelData?[0]
            else { return nil }
            data.frameLength = data.frameCapacity
            for i in tone.samples.indices { dst[i] = Float(tone.samples[i]) / 32768 }
            buffer = data
            player = AVAudioPlayerNode()
            engine.attach(player)
            if channel == .drill {
                let unit = AVAudioUnitVarispeed()
                speed = unit
                engine.attach(unit)
                try engine.connectNode(player, to: unit, format: format)
                try engine.connectNode(unit, to: engine.mainMixerNode, format: format)
            } else {
                speed = nil
                try engine.connectNode(player, to: engine.mainMixerNode, format: format)
            }
        }

        func update(_ voice: GasVoice?) {
            guard let voice else {
                if player.isPlaying { player.stop() }
                return
            }
            let mix = voice.mix
            let peak = max(mix.left, mix.right)
            player.volume = Float(peak) / 127
            player.pan = peak > 0 ? Float(mix.right - mix.left) / Float(peak) : 0
            speed?.rate = voice.rate(sampleRate: Int(buffer.format.sampleRate))
            guard !player.isPlaying else { return }
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            do { try player.playAudio() } catch { player.stop() }
        }
    }

    init(_ weapon: Weapon, assets: CombatAssets) {
        self.weapon = weapon
        let channels: [GasVoice.Channel] = weapon == .drill ? [.pull, .drill, .contact] : [.saw, .contact]
        for channel in channels {
            if let tone = channel.tone(in: assets[weapon]) {
                voices[channel] = try? Loop(channel, tone: tone, engine: engine)
            }
        }
    }

    func apply(_ active: [GasVoice]) {
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        for (key, loop) in voices {
            loop.update(active.first { $0.channel == key })
        }
    }

    func stop() {
        for loop in voices.values { loop.player.stop() }
        engine.stop()
    }
}
