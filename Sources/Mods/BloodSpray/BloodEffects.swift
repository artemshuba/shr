import AtomicBase
import SH1Game
import SH1Rendering
import SHCore
import simd

/// The blood in the air of one encounter.
@MainActor
final class BloodEffects {
    /// Of all hits. A saw that never stops keeps fewer in the air, and beyond it the oldest go first.
    private static let capacity = 40

    /// Seconds. Wounds that follow each other faster come from a saw or a drill.
    private static let cutPause = 0.15

    let root = Node(name: "Blood")
    let material: ShaderMaterial
    private(set) var bursts = [BloodBurst]()
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let origin: SIMD3<Float>
    /// `nil` until the first frame. Hits before the option is turned on leave nothing.
    private var lastSerial: Int?
    private var clock = 0.0
    private var isDrawn = false

    init(in scene: StreetScene) {
        origin = scene.origin
        material = scene.material(shader: BloodShader.id)
        material.textures = [.generated(CloudNoise.picture(), colorEncoding: .linear)]
        part.material = material
        part.castsShadows = false
        let node = Node(name: "Blood in the air")
        node.addComponent(part)
        root.addChild(node)
        ShaderWarmup.add([BloodShader.id], to: root)
    }

    func update(_ frame: StreetFrame) {
        guard let wounds = frame.wounds else { return }

        advance(wounds)
        guard isDrawn || !bursts.isEmpty else { return }

        var quads = [ParticleQuad]()
        for spray in bursts {
            spray.append(to: &quads, clock: clock, view: frame.view, origin: origin, light: frame.light.color)
        }
        // From the back to the front.
        quads.sort { simd_dot($0.middle, frame.view.forward) > simd_dot($1.middle, frame.view.forward) }
        isDrawn = !quads.isEmpty

        var vertices = [Vertex]()
        vertices.reserveCapacity(quads.count * 6)
        for quad in quads { quad.append(to: &vertices) }
        part.mesh.mutateVertices { $0 = vertices }
    }

    /// Takes in the new hits and drops the old ones.
    private func advance(_ wounds: Wounds) {
        var last = lastSerial ?? wounds.latest.last?.serial ?? -1
        if wounds.clock < clock {
            // A new encounter starts without blood.
            bursts.removeAll()
            last = -1
        }
        clock = wounds.clock
        if let clearing = wounds.clearing { bursts.removeAll { $0.time <= clearing } }

        for wound in wounds.latest where wound.serial > last {
            last = wound.serial
            let isCut = wound.bullet == nil && bursts.last.map { wound.time - $0.time < Self.cutPause } == true
            bursts.append(BloodBurst(wound, isPart: isCut))
        }
        lastSerial = last
        bursts.removeAll { Float(clock - $0.time) >= $0.life }
        bursts.removeFirst(max(0, bursts.count - Self.capacity))
    }
}
