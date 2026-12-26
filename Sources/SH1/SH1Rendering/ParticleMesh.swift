import AtomicBase
import SH1Assets
import SHCore
import simd

/// The fumes, the water and the lights in the sky of ``ParticlePicture``. All of them add their color to the picture
/// behind them or take it out, so their order hardly matters. Many faint drops lie over each other, so what each one
/// loses to the five bits of a channel counts, as it does in ``StormMesh``.
@MainActor
final class ParticleMesh {
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// Colors of a texture keep its brightness at this value.
    private static let neutral: Float = 128
    /// The brightest plain color.
    private static let fullColor: Float = 255
    /// From the corner of a texel to its middle.
    private static let middle: Float = 0.5
    /// func_80064FC0 sorts the round light before the surface that it shines on, whichever way that one leans. This is
    /// how much closer to the eye it has to be for that, in metres: its own radius and the 32 units of the original.
    private static let glowStep: Float = 0.35

    private let node = Node(name: "Particles")
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let material: ShaderMaterial

    init(parent: Node, sheets: ParticleSheets) {
        material = StormMesh.material(
            TextureAsset(width: ParticleSheets.width, height: ParticleSheets.height, bytes: sheets.rgba))
        part.castsShadows = false
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([StormMesh.id], to: parent)
    }

    /// - Parameters:
    ///   - view: Where the picture is taken from.
    ///   - origin: The renderer's origin on the map.
    ///   - brightness: What the brightness screen has added to every pixel, 0 to 1.
    func update(_ picture: ParticlePicture?, view: CameraView, origin: SIMD3<Float>, brightness: Float) {
        let packets = picture?.packets ?? [], spray = picture?.spray ?? []
        node.isVisible = !packets.isEmpty || !spray.isEmpty
        guard node.isVisible else { return }

        material.parameters.vector0 = SIMD4(0, brightness, 0, 0)
        let vertices = packets.flatMap { Self.vertices(of: $0, view: view, origin: origin) }
        let drops = spray.flatMap { Self.vertices(ofSpray: $0, view: view, origin: origin) }
        part.mesh.mutateVertices { $0 = vertices + drops }
    }

    private static func vertices(
        ofSpray face: [ParticlePicture.Corner], view: CameraView, origin: SIMD3<Float>
    ) -> [Vertex] {
        triangles.map { index in
            let corner = face[index], light = corner.light / fullColor
            let point =
                corner.place - origin + view.pictureRight * corner.offset.x + view.pictureUp * corner.offset.y
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(light.x, light.y, light.z), uv: .zero,
                uv1: Vector2(StormMesh.Kind.plain.rawValue, 0))
        }
    }

    private static func vertices(
        of packet: ParticlePicture.Packet, view: CameraView, origin: SIMD3<Float>
    ) -> [Vertex] {
        let kind: StormMesh.Kind = packet.subtracts ? .subtracts : .adds
        let size = SIMD2(Float(ParticleSheets.width), Float(ParticleSheets.height))
        let start = SIMD2(middle, Float(ParticleSheets.line(of: packet.sheet)) + middle)
        return triangles.map { index in
            let corner = packet.corners[index], light = corner.light / neutral, uv = (corner.texel + start) / size
            var point = corner.place - origin + view.pictureRight * corner.offset.x + view.pictureUp * corner.offset.y
            if packet.sheet == .glow {
                let depth = view.depth(of: point)
                point = view.eye + (point - view.eye) * max(depth - glowStep, depth / 2) / depth
            }
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(light.x, light.y, light.z),
                uv: Vector2(uv.x, uv.y), uv1: Vector2(kind.rawValue, 0))
        }
    }
}
