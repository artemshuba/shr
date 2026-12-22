import DiscKit
import Observation
import SHRGame
import SHRRendering

@MainActor @Observable
final class LocationSession {
    let stage: Stage
    let map: MapScene
    private let hero: CharacterModel
    // Publish only the fields displayed in the HUD, never the entire simulation per frame.
    @ObservationIgnored private var world: World
    @ObservationIgnored private var firstTick = true
    @ObservationIgnored var running = false
    private(set) var controlling: Bool
    private(set) var position: SIMD3<Float>
    private(set) var keys = Set<Control>()
    var fog: Bool
    var fov: Float

    init(world: World, hero: CharacterModel, stage: Stage) {
        self.world = world
        self.hero = hero
        self.stage = stage
        map = world.map
        controlling = world.controlling
        position = world.camera.position
        fog = world.map.location == .town
        fov = world.defaultFOV
        stage.install(map)
        render()
    }

    func reset() {
        stopMoving()
        world.reset()
        fog = map.location == .town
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

    func look(horizontal: Float, vertical: Float) {
        world.look(horizontal: horizontal, vertical: vertical)
        render()
    }

    func key(_ key: Control, down: Bool) {
        if down {
            if keys.isEmpty && !controlling { firstTick = true }
            keys.insert(key)
        } else { keys.remove(key) }
    }

    func stopMoving() { keys.removeAll(); running = false }

    func tick(seconds: Double) {
        guard controlling || !keys.isEmpty else { return }
        // On-demand mode can leave a stale delta spanning the entire pause.
        if firstTick { firstTick = false; return }
        world.advance(seconds: seconds, controls: keys, running: running)
        render()
    }

    func render() {
        if !controlling { position = world.camera.position }
        stage.render(camera: world.camera, fov: fov, fog: fog, player: world.visiblePlayer, hero: hero)
    }
}
