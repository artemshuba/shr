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
    private var shadow: Node?
    public var isVisible: Bool { shadow != nil }

    public init(parent: Node) {
        let node = Node(name: "Character")
        node.addComponent(component)
        parent.addChild(node)
    }

    public func clear() {
        shadow?.removeFromParent()
        shadow = nil
        component.mesh = Mesh(vertices: [])
        component.material = nil
    }

    public func install(uvs: [SIMD2<Float>], shadowParent: Node) {
        shadow?.removeFromParent()
        component.mesh = Mesh(vertices: uvs.map {
            Vertex(position: .zero, color: Vector3(1,1,1), uv: Vector2($0.x,$0.y))
        })
        // Soft contact shadow for the unlit street materials.
        var pixels = [UInt8]()
        for y in 0..<32 {
            for x in 0..<32 {
                let u = (Float(x)-15.5)/15.5, v = (Float(y)-15.5)/15.5
                let t = max(0, 1-u*u-v*v)
                pixels += [0,0,0,UInt8(185*t*t)]
            }
        }
        let image = TextureAsset(width: 32, height: 32, bytes: pixels)
        let corners: [SIMD2<Float>] = [[0,0],[1,0],[0,1],[0,1],[1,0],[1,1]]
        let mesh = Mesh(vertices: corners.map {
            Vertex(position: Vector3(($0.x-0.5)*1.24,0,($0.y-0.5)*1.24), color: Vector3(1,1,1), uv: Vector2($0.x,$0.y))
        })
        let part = MeshComponent(mesh: mesh)
        part.material = TextureMaterial(diffuse: .generated(image), lightingEnabled: false,
                                        blendMode: .alphaBlend, cullMode: .none)
        part.depthBias = .decal
        let node = Node(name: "Contact shadow")
        node.addComponent(part)
        shadowParent.addChild(node)
        shadow = node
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
        shadow?.position = Vector3(center.x, center.y + 0.004, center.z)
    }
}
