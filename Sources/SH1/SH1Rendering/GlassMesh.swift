import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// The pieces of the broken windows. They add their light to what is behind them.
@MainActor
final class GlassMesh {
    /// The picture has this many shapes on a side.
    private static let shapes: Float = 4
    /// The original draws no piece whose middle is farther from that of the picture, in pixels.
    private static let reach = SIMD2<Float>(200, 160)
    private static let lines: Float = 255

    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private var isEmpty = true

    init(parent: Node, picture: DiscPicture) {
        let image = TextureAsset(width: picture.width, height: picture.height, bytes: picture.rgba)
        let material = TextureMaterial(
            diffuse: .generated(image), lightingEnabled: false, usesVertexColor: true, blendMode: .additive,
            cullMode: .none)
        material.colorEncoding = .linear
        part.material = material
        part.castsShadows = false
        let node = Node(name: "Glass")
        node.addComponent(part)
        parent.addChild(node)
    }

    /// - Parameters:
    ///   - view: In the scene.
    ///   - origin: The renderer's origin on the map, where the pieces are.
    func update(_ shards: [GlassShard], view: CameraView, origin: SIMD3<Float>, fov: Float) {
        guard !(shards.isEmpty && isEmpty) else { return }

        isEmpty = shards.isEmpty
        let pixels = Self.lines / 2 / tan(fov * .pi / 360)
        var vertices = [Vertex]()
        vertices.reserveCapacity(shards.count * 6)
        for shard in shards where Self.isShown(shard, view: view, origin: origin, pixels: pixels) {
            for corner in [0, 1, 2, 2, 1, 3] {
                let point = shard.corners[corner] - origin
                let texel = SIMD2<Float>(shard.cell) + SIMD2(Float(corner % 2), Float(corner / 2))
                vertices.append(
                    Vertex(
                        position: Vector3(point.x, point.y, point.z), color: Vector3(1, 1, 1),
                        uv: Vector2(texel.x / Self.shapes, texel.y / Self.shapes)))
            }
        }
        part.mesh.mutateVertices { $0 = vertices }
    }

    private static func isShown(_ shard: GlassShard, view: CameraView, origin: SIMD3<Float>, pixels: Float) -> Bool {
        let middle = (shard.corners[0] + shard.corners[3]) / 2 - origin - view.eye
        let depth = simd_dot(middle, view.forward)
        guard depth > 0 else { return false }

        let place = SIMD2(simd_dot(middle, view.right), simd_dot(middle, view.up)) * pixels / depth
        return abs(place.x) <= reach.x && abs(place.y) <= reach.y
    }
}
