import AtomicBase
import SH1Assets
import SH1Game
import SH1Rendering
import simd

/// The debris and marks of one encounter.
@MainActor
final class StreetImpacts {
    let root = Node(name: "Surface impacts")
    let marks: ImpactMarks
    let particleMaterial: ShaderMaterial
    private let street: StreetRay
    private let origin: SIMD3<Float>
    private let particles = MeshComponent(mesh: Mesh(vertices: []))
    private var bursts = [ImpactBurst]()
    /// `nil` until the first frame. Shots before the option is turned on leave nothing.
    private var lastSerial: Int?
    private var clock = 0.0
    private var drawn = false

    init(in scene: StreetScene) {
        street = StreetRay(scene.map.batches)
        origin = scene.origin
        marks = ImpactMarks(parent: root, scene: scene)
        particleMaterial = scene.material(shader: ImpactShader.id)
        particles.material = particleMaterial
        particles.castsShadows = false
        let node = Node(name: "Impact debris")
        node.addComponent(particles)
        root.addChild(node)
        ShaderWarmup.add([ImpactShader.id], to: root)
    }

    func update(_ frame: StreetFrame) {
        guard let shots = frame.strayShots else { return }

        var last = lastSerial ?? shots.shots.last?.serial ?? -1
        if shots.clock < clock {
            // A new encounter starts on a clean street.
            bursts.removeAll()
            marks.clear()
            last = -1
        }
        clock = shots.clock

        for shot in shots.shots where shot.serial > last {
            last = shot.serial
            guard let hit = street.first(from: shot.origin, along: shot.delta) else { continue }

            bursts.append(ImpactBurst(hit, shot: shot))
            marks.add(hit, shot: shot, street: street, origin: origin)
        }
        lastSerial = last
        marks.update(clock: clock)

        bursts.removeAll { clock - $0.time > ImpactBurst.duration }
        guard drawn || !bursts.isEmpty else { return }

        var vertices = [Vertex]()
        for burst in bursts { burst.append(to: &vertices, clock: clock, view: frame.view, origin: origin) }
        drawn = !vertices.isEmpty
        particles.mesh.mutateVertices { $0 = vertices }
    }
}
