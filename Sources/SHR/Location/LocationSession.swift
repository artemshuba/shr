import SHRendering
import SHCore
import SH1Assets
import Observation
import SH1Game
import SH1Rendering

@MainActor @Observable
final class LocationSession {
    let stage: Stage
    let map: MapScene
    private let hero: CharacterModel
    // Only publish changes needed by the menus, input and subtitles.
    @ObservationIgnored private var world: World
    @ObservationIgnored private var firstTick = true
    @ObservationIgnored var running = false
    private(set) var controlling: Bool
    private(set) var keys = Set<Control>()
    var enhanced: Bool {
        didSet { stage.setEnhancedTextures(enhanced) }
    }
    private(set) var inOpening = false
    private(set) var subtitle: String?
    private(set) var fog = FogMode.original
    var continuous: Bool { controlling || !keys.isEmpty || fog == .layered }

    func setFog(_ mode: FogMode) throws {
        try stage.setFog(mode)
        fog = mode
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
        controlling = world.controlling
        fov = world.defaultFOV
        stage.install(world.map)
        enhanced = stage.hasEnhancedTextures
        if enhanced { stage.setEnhancedTextures(true) }
        render()
    }

    func reset() {
        stopMoving()
        world.reset()
        try? setFog(.original)
        fov = world.defaultFOV
        firstTick = true
        render()
    }

    func controlHarry(_ enabled: Bool) {
        guard enabled != controlling else { return }
        stopMoving()
        world.controlHarry(enabled)
        controlling = world.controlling
        fov = world.defaultFOV
        firstTick = true
        render()
    }

    func skipOpening() {
        stopMoving()
        world.skipOpening()
        render()
    }

    func look(horizontal: Float, vertical: Float) {
        world.look(horizontal: horizontal, vertical: vertical)
        render()
    }

    func key(_ key: Control, down: Bool) {
        guard !inOpening else { return }
        if down {
            if keys.isEmpty && !controlling { firstTick = true }
            keys.insert(key)
        } else { keys.remove(key) }
    }

    func stopMoving() { keys.removeAll(); running = false }

    func tick(seconds: Double) {
        guard continuous else { return }
        // On-demand mode can leave a stale delta spanning the entire pause.
        if firstTick { firstTick = false; return }
        world.advance(seconds: seconds, controls: keys, running: running)
        render()
    }

    func render() {
        let playing = world.opening != nil
        if playing != inOpening { inOpening = playing }
        if subtitle != world.opening?.subtitle { subtitle = world.opening?.subtitle }
        let frame = world.presentation
        stage.render(camera: frame.camera, fov: world.opening?.fov ?? fov,
                     player: frame.player, hero: hero, sceneTime: world.sceneTime)
    }
}
