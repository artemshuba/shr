import AtomicBase
import SHCore
import simd

/// A layer in front of everything that the camera sees, the rain included.
@MainActor
struct ScreenCover {
    /// Just beyond the near plane.
    private static let distance: Float = 0.052
    /// For the layer that comes after all others, closer to the near plane.
    static let lastDistance: Float = 0.051
    /// Half the size of the layer. It covers any window from this close.
    private static let reach: Float = 1
    /// The corners of the layer in its two triangles.
    private static let corners: [SIMD2<Float>] = [[-1, 1], [1, 1], [-1, -1], [-1, -1], [1, 1], [1, -1]]

    private let node: Node
    private let part: MeshComponent
    private let distance: Float

    /// Nothing shows before the first ``place(before:)``.
    init(name: String, parent: Node, material: ShaderMaterial, distance: Float = Self.distance) {
        self.distance = distance
        let empty = Vertex(position: .zero, color: .zero, uv: .zero)
        part = MeshComponent(mesh: Mesh(vertices: Array(repeating: empty, count: Self.corners.count)))
        part.castsShadows = false
        part.renderLayer = .foreground
        part.material = material
        node = Node(name: name)
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
    }

    func hide() { node.isVisible = false }

    /// - Parameter view: In the renderer's space.
    func place(before view: CameraView) {
        node.isVisible = true
        let center = view.point(at: [0, 0, distance])
        part.mesh.mutateVertices { vertices in
            for (index, corner) in Self.corners.enumerated() {
                let point = center + (view.pictureRight * corner.x + view.pictureUp * corner.y) * Self.reach
                vertices[index].position = Vector3(point.x, point.y, point.z)
            }
        }
    }
}
