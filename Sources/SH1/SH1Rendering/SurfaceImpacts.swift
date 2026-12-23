import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// The street's answer to bullets that miss: dust and chips from stone, sparks from metal, splinters from wood, and a
/// mark that stays. This is an enhancement. The original shows and plays nothing there.
@MainActor
final class SurfaceImpacts {
    enum ImpactError: Error { case unavailable }

    let marks: ImpactMarks
    private let street: StreetRay
    private let particles = MeshComponent(mesh: Mesh(vertices: []))
    private let particleMaterial: ShaderMaterial
    private let root = Node(name: "Surface impacts")
    private var bursts = [ImpactBurst]()
    private var lastSerial: Int
    private var clock: Double
    private var drawn = false

    /// - Parameter shots: The state when the option is chosen. Earlier shots leave nothing.
    init(parent: Node, batches: [MapScene.Batch], fog: Bool, after shots: StrayShots?) {
        street = StreetRay(batches)
        marks = ImpactMarks(parent: root, fog: fog)
        particleMaterial = ImpactShader.material(fog: fog)
        particles.material = particleMaterial
        particles.castsShadows = false
        lastSerial = shots?.shots.last?.serial ?? -1
        clock = shots?.clock ?? 0
        let node = Node(name: "Impact debris")
        node.addComponent(particles)
        root.addChild(node)
        parent.addChild(root)
    }

    func setFog(_ enabled: Bool) {
        particleMaterial.parameters.vector0.w = enabled ? 1 : 0
        marks.material.parameters.vector0.w = enabled ? 1 : 0
    }

    func remove() { root.removeFromParent() }

    func update(_ shots: StrayShots, view: CameraView, origin: SIMD3<Float>) {
        if shots.clock < clock {
            // A new encounter starts on a clean street.
            bursts.removeAll()
            marks.clear()
            lastSerial = -1
        }
        clock = shots.clock

        for shot in shots.shots where shot.serial > lastSerial {
            lastSerial = shot.serial
            guard let hit = street.first(from: shot.origin, along: shot.delta) else { continue }

            bursts.append(ImpactBurst(hit, shot: shot))
            marks.add(hit, shot: shot, street: street, origin: origin)
        }
        marks.update(clock: clock)

        bursts.removeAll { clock - $0.time > ImpactBurst.duration }
        guard drawn || !bursts.isEmpty else { return }

        var vertices = [Vertex]()
        for burst in bursts { burst.append(to: &vertices, clock: clock, view: view, origin: origin) }
        drawn = !vertices.isEmpty
        particles.mesh.mutateVertices { $0 = vertices }
    }
}
