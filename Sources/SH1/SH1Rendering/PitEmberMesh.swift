import AtomicBase
import Metal
import SHCore
import simd

/// Draws every ``PitEmber`` as a short streak with a glow, by `pit_ember` in PitFlame.metal.
@MainActor
final class PitEmberMesh {
    static let id = "shr.map1_s05.ember"
    /// The picture reaches so many radii of the ember around it, for the glow.
    private static let glow: Float = 9
    /// The corners of a streak in its two triangles: along it, and across.
    private static let corners: [SIMD2<Float>] = [[-1, 1], [1, 1], [-1, -1], [-1, -1], [1, 1], [1, -1]]
    private static let hidden = Vertex(position: .zero, color: .zero, uv: .zero)

    private let node = Node(name: "Pit embers")
    private let part: MeshComponent

    init(parent: Node) {
        part = MeshComponent(
            mesh: Mesh(vertices: Array(repeating: Self.hidden, count: PitEmber.count * Self.corners.count)))
        part.castsShadows = false
        part.material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    func hide() { node.isVisible = false }

    /// - Parameters:
    ///   - pit: The middle of the pit on the floor, in the renderer's space.
    ///   - view: In the renderer's space.
    func update(at pit: SIMD3<Float>, time: Double, view: CameraView) {
        node.isVisible = true
        let embers = PitEmber.shown(at: time)
        part.mesh.mutateVertices { vertices in
            for index in 0..<PitEmber.count {
                let first = index * Self.corners.count
                guard index < embers.count else {
                    for corner in Self.corners.indices { vertices[first + corner] = Self.hidden }
                    continue
                }

                Self.write(embers[index], at: pit, view: view, to: &vertices, from: first)
            }
        }
    }

    private static func write(
        _ ember: PitEmber, at pit: SIMD3<Float>, view: CameraView, to vertices: inout [Vertex], from first: Int
    ) {
        let head = pit + ember.position, tail = pit + ember.tail
        let way = head - tail
        // Its direction on the screen.
        let flat = SIMD2(simd_dot(way, view.right), simd_dot(way, view.up))
        let length = simd_length(flat)
        let turn = length > 1e-5 ? flat / length : [1, 0]
        let along = view.right * turn.x + view.up * turn.y
        let across = view.up * turn.x - view.right * turn.y
        let reach = ember.size * glow
        let middle = (head + tail) / 2, half = length / 2 + reach

        for (index, corner) in corners.enumerated() {
            let point = middle + along * corner.x * half + across * corner.y * reach
            // In radii of the ember: the place on the picture, and half the length of the streak.
            vertices[first + index] = Vertex(
                position: Vector3(point.x, point.y, point.z),
                color: Vector3(ember.heat, length / 2 / ember.size, 0),
                uv: Vector2(corner.x * half / ember.size, corner.y * glow))
        }
    }
}
