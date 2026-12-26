import AtomicBase
import SH1Assets
import SHCore
import simd

/// The faces that some functions lay over the ground, see ``PaintedGround``.
@MainActor
final class PaintedGroundMesh {
    private static let triangles = [0, 1, 2, 2, 1, 3]
    /// From the corner of a texel to its middle.
    private static let middle: Float = 0.5
    /// func_800D2364 sorts the light before the floor of the lighthouse, 64 units of the original closer to the eye, and
    /// func_800EC4B4 the ground behind the one on the map, 128 units farther away. Metres
    private static let lightStep: Float = 0.25, groundStep: Float = -0.5

    private let node = Node(name: "Painted ground")
    private let part = MeshComponent(mesh: Mesh(vertices: []))
    private let material: ShaderMaterial
    private let size: SIMD2<Float>

    init(parent: Node, sheet: PaintedGroundSheet) {
        size = SIMD2(Float(PaintedGroundSheet.side), Float(sheet.height))
        material = StormMesh.material(
            TextureAsset(width: PaintedGroundSheet.side, height: sheet.height, bytes: sheet.rgba))
        part.castsShadows = false
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([StormMesh.id], to: parent)
    }

    /// - Parameters:
    ///   - light: Of the lamp. Only the changing ground takes it.
    ///   - origin: The renderer's origin on the map.
    ///   - isSmooth: Whether the pictures are smooth, for Enhanced.
    ///   - brightness: What the brightness screen has added to every pixel, 0 to 1.
    func update(
        _ ground: PaintedGround?, light: FloorLight?, view: CameraView, origin: SIMD3<Float>, isSmooth: Bool,
        brightness: Float
    ) {
        node.isVisible = ground != nil
        guard let ground else { return }

        material.parameters.vector0 = SIMD4(isSmooth ? 1 : 0, brightness, 0, 0)
        let isLit = ground.look == .changing, step = isLit ? Self.groundStep : Self.lightStep
        let vertices = ground.faces.flatMap { face in
            let corners = face.corners.map { corner in
                let color = isLit ? light.map { $0.tint * Float($0.level(at: corner.place)) / 128 } : nil
                return vertex(
                    corner, color: (color ?? [1, 1, 1]) * corner.light, kind: face.covers ? .covers : .adds,
                    at: Self.moved(corner.place - origin, by: step, in: view))
            }
            return Self.triangles.map { corners[$0] }
        }
        part.mesh.mutateVertices { $0 = vertices }
    }

    private func vertex(
        _ corner: PaintedGround.Corner, color: SIMD3<Float>, kind: StormMesh.Kind, at point: SIMD3<Float>
    ) -> Vertex {
        let uv = (corner.texel + Self.middle) / size
        return Vertex(
            position: Vector3(point.x, point.y, point.z), color: Vector3(color.x, color.y, color.z),
            uv: Vector2(uv.x, uv.y), uv1: Vector2(kind.rawValue, 0))
    }

    /// The same place in the picture, but closer to the eye. A point behind the eye stays where it is.
    private static func moved(_ point: SIMD3<Float>, by step: Float, in view: CameraView) -> SIMD3<Float> {
        let depth = view.depth(of: point)
        return depth > 0 ? view.eye + (point - view.eye) * max(depth - step, depth / 2) / depth : point
    }
}
