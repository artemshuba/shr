import AtomicBase
import Metal
import SHCore
import simd

/// The flame of the lighter in Enhanced, drawn by `lighter_fire` in Fire.metal instead of the disc's sprite.
@MainActor
final class LighterFire {
    private static let id = "shr.map0_s00.fire"
    /// The picture with the glow around the flame, in metres.
    private static let side: Float = 0.5
    /// Moves the picture in front of the fingers, in metres.
    private static let advance: Float = 1.0 / 16
    /// The shader's noise repeats after this many seconds, which keeps the time exact in a long game.
    private static let period = 1024.0
    /// The corners of the picture in its two triangles, from the top left.
    private static let corners: [SIMD2<Float>] = [[0, 0], [1, 0], [0, 1], [0, 1], [1, 0], [1, 1]]

    private let node = Node(name: "Lighter fire")
    private let part: MeshComponent
    private let material: ShaderMaterial

    init(parent: Node) {
        let empty = Vertex(position: .zero, color: .zero, uv: .zero)
        part = MeshComponent(mesh: Mesh(vertices: Array(repeating: empty, count: Self.corners.count)))
        part.castsShadows = false
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Fire")
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "lighter_fire", library: library))
    }

    func hide() { node.isVisible = false }

    /// - Parameters:
    ///   - share: How far the light of the lighter has replaced the darkness.
    ///   - eye: The camera in the renderer's space.
    func update(
        _ motion: FlameMotion, share: Float, time: Double, eye: SIMD3<Float>, yaw: Float, pitch: Float
    ) {
        node.isVisible = motion.flame != nil
        guard let flame = motion.flame else { return }

        let right = SIMD3<Float>(cos(yaw), 0, sin(yaw))
        let up = SIMD3<Float>(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
        let center = flame + simd_normalize(eye - flame) * Self.advance
        part.mesh.mutateVertices { vertices in
            for (index, corner) in Self.corners.enumerated() {
                let point = center + (right * (corner.x - 0.5) + up * (0.5 - corner.y)) * Self.side
                vertices[index] = Vertex(
                    position: Vector3(point.x, point.y, point.z), color: Vector3(1, 1, 1),
                    uv: Vector2(corner.x, corner.y))
            }
        }
        material.parameters.vector0 = SIMD4(
            Float(time.truncatingRemainder(dividingBy: Self.period)), simd_dot(motion.lean, right),
            motion.brightness * share, Self.side)
    }
}
