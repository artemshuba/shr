import AtomicBase
import SH1Assets
import SH1Game
import SHCore
import simd

/// The flame of the lighter as the sprite of func_8003E740, added to the picture behind it.
@MainActor
final class LighterSprite {
    /// Harry's right hand.
    static let hand = 10
    /// The original sorts the flame two entries of its table in front of its center, so it covers the hand.
    /// In metres.
    private static let advance: Float = 1.0 / 16
    /// From the first texel to the last, in shares of the picture.
    private static let inset = 0.5 / Float(FlameSprite.size)
    /// The corners of ``LighterFlame/corners`` in the two triangles.
    private static let triangles = [0, 1, 2, 2, 1, 3]

    private let node = Node(name: "Lighter flame")
    private let part: MeshComponent

    init(parent: Node, picture: FlameSprite) {
        let empty = Vertex(position: .zero, color: .zero, uv: .zero)
        part = MeshComponent(mesh: Mesh(vertices: Array(repeating: empty, count: Self.triangles.count)))
        part.castsShadows = false
        let image = TextureAsset(width: FlameSprite.size, height: FlameSprite.size, bytes: picture.rgba)
        part.material = Rainfall.material(image)
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
    }

    /// - Parameters:
    ///   - placement: From Harry's own space to the renderer's.
    ///   - view: In the renderer's space.
    func update(_ flame: LighterFlame?, pose: CharacterPose?, placement: simd_float4x4, view: CameraView) {
        node.isVisible = flame != nil && pose != nil
        guard let flame, let pose else { return }

        let point = placement * pose.joints[Self.hand] * SIMD4(flame.offset, 1)
        let center = SIMD3(point.x, point.y, point.z)
        let front = center + simd_normalize(view.eye - center) * Self.advance
        part.mesh.mutateVertices { vertices in
            for (index, corner) in Self.triangles.enumerated() {
                let offset = flame.corners[corner]
                let point = front + view.pictureRight * offset.x + view.pictureUp * offset.y
                vertices[index] = Vertex(
                    position: Vector3(point.x, point.y, point.z),
                    color: Vector3(flame.shade, flame.shade, flame.shade),
                    uv: Vector2(
                        corner % 2 == 0 ? Self.inset : 1 - Self.inset, corner < 2 ? Self.inset : 1 - Self.inset))
            }
        }
    }
}
