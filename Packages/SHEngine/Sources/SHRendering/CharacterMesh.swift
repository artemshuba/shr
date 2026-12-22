import AtomicBase
import Foundation

/// Dynamic vertices are already posed in model space by the game.
@MainActor
public final class CharacterMesh {
    private let component = MeshComponent(mesh: Mesh(vertices: []))
    public var material: (any Material)? {
        get { component.material }
        set { component.material = newValue }
    }
    public private(set) var isVisible = false

    public init(parent: Node) {
        let node = Node(name: "Character")
        node.addComponent(component)
        parent.addChild(node)
    }

    public func clear() {
        isVisible = false
        component.mesh = Mesh(vertices: [])
        component.material = nil
    }

    public func install(uvs: [SIMD2<Float>]) {
        isVisible = !uvs.isEmpty
        component.mesh = Mesh(vertices: uvs.map {
            Vertex(position: .zero, color: Vector3(1,1,1), uv: Vector2($0.x,$0.y))
        })
    }

    public func update(positions: [SIMD3<Float>], center: SIMD3<Float>, yaw: Float,
                        unitsPerMeter: Float, originHeight: Float) {
        let c = cos(yaw), s = sin(yaw)
        component.mesh.mutateVertices { vertices in
            for i in positions.indices {
                let v = positions[i] / unitsPerMeter
                vertices[i].position = Vector3(center.x + c*v.x - s*v.z, center.y + originHeight + v.y,
                                               center.z + s*v.x + c*v.z)
            }
        }
    }
}
