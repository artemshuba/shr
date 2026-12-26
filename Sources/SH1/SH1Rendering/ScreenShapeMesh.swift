import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// The light that some functions of the amusement park lay over the picture, see ``ScreenShape``.
@MainActor
final class ScreenShapeMesh {
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// A shape that covers everything is this far from the eye. Metres
    private static let front: Float = 0.06

    private let node = Node(name: "Screen shapes")
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    /// None of the shapes has a picture.
    private let material = StormMesh.material(TextureAsset(width: 1, height: 1, bytes: [255, 255, 255, 255]))

    init(parent: Node) {
        part.castsShadows = false
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([StormMesh.id], to: parent)
    }

    /// - Parameters:
    ///   - shapes: In the order in which they cover each other.
    ///   - brightness: What the brightness screen has added to every pixel, 0 to 1.
    func update(_ shapes: [ScreenShape], view: CameraView, fov: Float, brightness: Float) {
        node.isVisible = !shapes.isEmpty
        guard node.isVisible else { return }

        material.parameters.vector0 = SIMD4(0, brightness, 0, 0)
        let pixel = PALCamera.pixel(fov: fov)
        let vertices = shapes.flatMap { shape in
            let depth = max(shape.depth, Self.front), kind: StormMesh.Kind = shape.subtracts ? .takesPlain : .plain
            let corners = shape.corners.map { corner in
                let place = SIMD2<Float>(corner.point) * depth * pixel
                return Self.vertex(
                    view.point(at: [place.x, -place.y, depth]), color: SIMD3<Float>(corner.color) / 255, kind: kind,
                    isLast: shape.isLast)
            }
            return Self.triangles.map { corners[$0] }
        }
        part.mesh.mutateVertices { $0 = vertices }
    }

    private static func vertex(_ point: SIMD3<Float>, color: SIMD3<Float>, kind: StormMesh.Kind, isLast: Bool)
        -> Vertex
    {
        Vertex(
            position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
            uv1: Vector2(kind.rawValue, isLast ? 1 : 0))
    }
}
