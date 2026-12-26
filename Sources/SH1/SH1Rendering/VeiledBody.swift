import AtomicBase
import SH1Assets
import SHCore
import simd

/// A character that lets half of the picture behind it through, BlendMode_Average.
///
/// Every face mixes with those behind it, so the triangles need the order of the original's table, from the back to the
/// front. ``CharacterMesh`` keeps them in the order of the disc.
@MainActor
final class VeiledBody {
    /// The night shaders take the way from a joint to a vertex in 1/256 m.
    private static let units: Float = 256

    let material: ShaderMaterial

    private let node = Node(name: "Veiled character")
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let parts: [CharacterSkin.Part]

    init(parent: Node, model: CharacterModel, opacityThreshold: Float) {
        let atlas = model.atlas
        let image = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
        material = NightStreet.body(image: image, as: .veil, opacityThreshold: opacityThreshold)
        parts = model.blendingSkin.parts
        part.material = material
        part.castsShadows = false
        node.addComponent(part)
        parent.addChild(node)
    }

    func remove() { node.removeFromParent() }

    /// - Parameters:
    ///   - pose: In the space of the character.
    ///   - place: The origin of the character in the renderer's space.
    ///   - view: In the renderer's space.
    ///   - fade: How much of the light on the body is gone, from 0 to 1.
    func update(_ pose: CharacterPose, at place: SIMD3<Float>, yaw: Float, fade: Float, view: CameraView) {
        TranslucentBody.setFade(fade, on: material)
        var placement = simd_float4x4(simd_quatf(angle: -yaw, axis: [0, 1, 0]))
        placement.columns.3 = SIMD4(place, 1)
        let joints = pose.joints.map { placement * $0 }
        let shown = parts.filter { $0.variant.map(pose.variants.contains) ?? true }
        let vertices = shown.flatMap { $0.corners.map { Self.vertex(of: $0, joints: joints) } }

        let faces = stride(from: 0, to: vertices.count, by: 3).map { first in
            let middle = vertices[first..<first + 3].reduce(SIMD3<Float>.zero) {
                $0 + SIMD3($1.position.x, $1.position.y, $1.position.z)
            }
            return (first, depth: simd_dot(middle / 3 - view.eye, view.forward))
        }
        let sorted = faces.sorted { $0.depth > $1.depth }.flatMap { vertices[$0.0..<$0.0 + 3] }
        part.mesh.mutateVertices { $0 = sorted }
    }

    private static func vertex(of corner: CharacterSkin.Corner, joints: [simd_float4x4]) -> Vertex {
        let joint = joints[corner.joint]
        let point = joint * SIMD4(corner.point, 1), way = joint * SIMD4(corner.point, 0)
        let direction = joint * SIMD4(corner.normal, 0)
        let normal = simd_normalize(SIMD3(direction.x, direction.y, direction.z))
        let axis: SIMD3<Float> = abs(normal.x) < 0.5 ? [1, 0, 0] : [0, 1, 0]
        let side = simd_normalize(simd_cross(axis, normal))
        let offset = SIMD3(way.x, way.y, way.z) * units
        return Vertex(
            position: Vector3(point.x, point.y, point.z),
            color: Vector3(
                simd_dot(offset, normal), simd_dot(offset, side), simd_dot(offset, simd_cross(normal, side))),
            normal: Vector3(normal.x, normal.y, normal.z), uv: Vector2(corner.uv.x, corner.uv.y),
            tangent: VertexTangent(Vector3(side.x, side.y, side.z)))
    }
}
