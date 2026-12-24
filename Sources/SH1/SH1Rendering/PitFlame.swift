import AtomicBase
import Metal
import SHCore
import simd

/// The burning pit in Enhanced, drawn by `pit_flame` in PitFlame.metal instead of the disc's flames.
///
/// Layers that face the viewer cut through the flames at different depths. So the figure in the pit stands between
/// them, and the flames have a volume when the camera moves.
@MainActor
final class PitFlame {
    private static let id = "shr.map1_s05.flame"
    private static let layers = 16
    /// The space of the flames over the middle of the pit, in metres. PitFlame.metal has the same bottom and height, and lets them end inside this space.
    private static let bottom: Float = 0.45, top: Float = 3.45, radius: Float = 0.95
    /// What a metre of thick flames adds to the picture, where 1 is white.
    private static let density: Float = 2.6
    /// How much thicker the flames are between the viewer and the figure, which they almost hide in the original.
    private static let cover: Float = 3
    /// The shader's noise repeats after this many seconds, which keeps the time exact in a long game.
    private static let period = 1024.0
    /// The corners of a layer in its two triangles.
    private static let corners: [SIMD2<Float>] = [[-1, 1], [1, 1], [-1, -1], [-1, -1], [1, 1], [1, -1]]

    private let node = Node(name: "Pit flame")
    private let part: MeshComponent
    private let material: ShaderMaterial

    init(parent: Node) {
        let empty = Vertex(position: .zero, color: .zero, uv: .zero)
        part = MeshComponent(mesh: Mesh(vertices: Array(repeating: empty, count: Self.layers * Self.corners.count)))
        part.castsShadows = false
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    /// The shaders of the flames and of ``PitEmberMesh``.
    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let code = try OpeningFog.shader("Fire") + "\n" + OpeningFog.shader("PitFlame")
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, code: code)
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        for (id, function) in [(id, "pit_flame"), (PitEmberMesh.id, "pit_ember")] {
            try renderer.registerShaderMaterial(
                MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: function, library: library))
        }
    }

    func hide() { node.isVisible = false }

    /// - Parameters:
    ///   - pit: The middle of the pit on the floor, in the renderer's space.
    ///   - strength: How brightly the fire burns, around 1.
    ///   - view: In the renderer's space.
    func update(at pit: SIMD3<Float>, strength: Float, time: Double, view: CameraView) {
        node.isVisible = true
        let height = (Self.top - Self.bottom) / 2
        let middle = pit + [0, Self.bottom + height, 0]
        let away = simd_normalize(middle - view.eye)
        let right = simd_normalize(simd_cross(away, [0, 1, 0]))
        let up = simd_cross(right, away)
        // The outline of an upright cylinder, seen from the eye and along the way to it.
        let half = Self.radius * abs(away.y) + height * abs(up.y)
        let reach = Self.radius * abs(up.y) + height * abs(away.y)
        let step = 2 * reach / Float(Self.layers)

        part.mesh.mutateVertices { vertices in
            for layer in 0..<Self.layers {
                let nearness = (Float(layer) + 0.5) / Float(Self.layers)
                let center = middle + away * (reach - nearness * 2 * reach)
                let thickness = 1 + (Self.cover - 1) * simd_smoothstep(0.5, 0.65, nearness)
                for (index, corner) in Self.corners.enumerated() {
                    let point = center + right * corner.x * Self.radius + up * corner.y * half
                    vertices[layer * Self.corners.count + index] = Vertex(
                        position: Vector3(point.x, point.y, point.z), color: Vector3(thickness, 0, 0), uv: .zero)
                }
            }
        }
        material.parameters.vector0 = SIMD4(
            Float(time.truncatingRemainder(dividingBy: Self.period)), strength, step * Self.density, 0)
        material.parameters.vector1 = SIMD4(pit, 0)
    }
}
