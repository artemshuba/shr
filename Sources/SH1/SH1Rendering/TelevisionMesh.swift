import AtomicBase
import SH1Assets
import SHCore
import simd

/// The pictures on the televisions of the mall, see ``TelevisionScreen``.
@MainActor
final class TelevisionMesh {
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// Colors of a texture keep its brightness at this value.
    private static let neutral: Float = 128
    /// From the corner of a texel to its middle.
    private static let middle: Float = 0.5

    private let node = Node(name: "Televisions")
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let material: ShaderMaterial

    init(parent: Node, sheets: TelevisionSheets) {
        material = StormMesh.material(
            TextureAsset(width: TelevisionSheets.width, height: TelevisionSheets.height, bytes: sheets.rgba))
        part.castsShadows = false
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([StormMesh.id], to: parent)
    }

    /// - Parameters:
    ///   - origin: The renderer's origin on the map.
    ///   - isSmooth: Whether the pictures are smooth, for Enhanced.
    ///   - brightness: What the brightness screen has added to every pixel, 0 to 1.
    func update(_ screens: [TelevisionScreen], origin: SIMD3<Float>, isSmooth: Bool, brightness: Float) {
        node.isVisible = !screens.isEmpty
        guard node.isVisible else { return }

        material.parameters.vector0 = SIMD4(isSmooth ? 1 : 0, brightness, 0, 0)
        let vertices = screens.flatMap { Self.vertices(of: $0, origin: origin) }
        part.mesh.mutateVertices { $0 = vertices }
    }

    private static func vertices(of screen: TelevisionScreen, origin: SIMD3<Float>) -> [Vertex] {
        let size = SIMD2(Float(TelevisionSheets.width), Float(TelevisionSheets.height))
        let light = Float(screen.light) / neutral
        return triangles.map { index in
            let corner = screen.corners[index], point = corner.place - origin, uv = (corner.texel + middle) / size
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(light, light, light),
                uv: Vector2(uv.x, uv.y), uv1: Vector2(StormMesh.Kind.covers.rawValue, 0))
        }
    }
}
