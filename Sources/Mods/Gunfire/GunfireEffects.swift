import AtomicBase
import SH1Game
import SH1Rendering
import SHCore
import simd

/// The smoke and the flames of one encounter.
@MainActor
final class GunfireEffects {
    /// Of all puffs in the air. More than seven shotgun shells hang there at once, and then the oldest go first.
    private static let capacity = 120
    /// Seconds. A longer frame would throw the smoke too far.
    private static let longestFrame: Float = 0.1

    let root = Node(name: "Gunfire")
    let material: ShaderMaterial
    private(set) var puffs = [SmokePuff]()
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let origin: SIMD3<Float>
    /// The surfaces that stop the smoke.
    private let street: StreetRay
    private var flame: MuzzleFlame?
    /// `nil` until the first frame. Shots before the option is turned on leave nothing.
    private var lastSerial: Int?
    private var clock = 0.0
    private var isDrawn = false

    init(in scene: StreetScene) {
        origin = scene.origin
        street = StreetRay(scene.map.batches)
        material = scene.material(shader: GunfireShader.id)
        material.textures = [.generated(CloudNoise.picture(), colorEncoding: .linear)]
        part.material = material
        part.castsShadows = false
        let node = Node(name: "Smoke and flames")
        node.addComponent(part)
        root.addChild(node)
        ShaderWarmup.add([GunfireShader.id], to: root)
    }

    func update(_ frame: StreetFrame) {
        guard let discharges = frame.discharges else { return }

        advance(discharges, wind: frame.wind)
        let flash = frame.flash.flatMap { flash in flame.map { (flame: $0, flash: flash) } }
        guard isDrawn || !puffs.isEmpty || flash != nil else { return }

        var quads = smoke(in: frame)
        // From the back to the front.
        quads.sort { simd_dot($0.middle, frame.view.forward) > simd_dot($1.middle, frame.view.forward) }
        // The first smoke is too thin to hide the flame in it.
        if let flash {
            quads += flash.flame.quads(
                at: flash.flash.muzzle - origin, brightness: flash.flash.brightness, view: frame.view)
        }
        isDrawn = !quads.isEmpty
        var vertices = [Vertex]()
        vertices.reserveCapacity(quads.count * 6)
        for quad in quads { quad.append(to: &vertices) }
        part.mesh.mutateVertices { $0 = vertices }
    }

    /// Takes in the new shots and moves the smoke.
    private func advance(_ discharges: Discharges, wind: AirFlow?) {
        var last = lastSerial ?? discharges.latest.last?.serial ?? -1
        if discharges.clock < clock {
            // A new encounter starts in clean air.
            puffs.removeAll()
            flame = nil
            last = -1
            clock = 0
        }
        let seconds = min(Float(discharges.clock - clock), Self.longestFrame)
        clock = discharges.clock
        if let clearing = discharges.clearing { puffs.removeAll { $0.time <= clearing } }

        for discharge in discharges.latest where discharge.serial > last {
            last = discharge.serial
            puffs += SmokePuff.puffs(of: discharge, in: street)
            flame = MuzzleFlame(discharge) ?? flame
        }
        lastSerial = last

        puffs.removeAll { Float(clock - $0.time) >= $0.life }
        puffs.removeFirst(max(0, puffs.count - Self.capacity))
        guard let wind, seconds > 0 else { return }

        for index in puffs.indices {
            let age = Float(clock - puffs[index].time), place = puffs[index].position(age: age)
            puffs[index].blow(wind([place.x, place.z]), age: age, seconds: seconds, in: street)
        }
    }

    private func smoke(in frame: StreetFrame) -> [ParticleQuad] {
        let flash = frame.flash.map { (muzzle: $0.muzzle - origin, light: MuzzleFlame.lightColor * $0.brightness) }
        func light(at point: SIMD3<Float>) -> SIMD3<Float> {
            var color = frame.light.color(at: point)
            if let flash {
                let away = simd_distance(point, flash.muzzle) / MuzzleFlame.lightReach
                color += flash.light / (1 + away * away)
            }
            return color
        }

        return puffs.map { puff in
            let age = Float(clock - puff.time)
            // The fraction must stay below 1, where the next seed begins.
            let decay = min(age / puff.life, 0.99)
            return ParticleQuad(
                facing: frame.view, at: puff.position(age: age) - origin, radius: puff.radius(age: age),
                length: puff.length(age: age), opacity: puff.opacity(age: age),
                look: GunfireShader.Look.smoke + Float(puff.seed) + decay,
                light: light)
        }
    }
}
