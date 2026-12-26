import AtomicBase
import Metal
import SHCore
import simd

/// Darkens the finished picture while another place loads, or tints it for a scene, see `screen_shade` in Shade.metal.
@MainActor
final class ScreenShade {
    private static let id = "shr.shade"
    /// Just beyond the near plane.
    private static let distance: Float = 0.052
    /// Half the size of the layer. It covers any window from this close.
    private static let reach: Float = 1
    /// The corners of the layer in its two triangles.
    private static let corners: [SIMD2<Float>] = [[-1, 1], [1, 1], [-1, -1], [-1, -1], [1, 1], [1, -1]]

    private let node = Node(name: "Shade")
    private let part: MeshComponent
    private let material: ShaderMaterial

    init(parent: Node) {
        let empty = Vertex(position: .zero, color: .zero, uv: .zero)
        part = MeshComponent(mesh: Mesh(vertices: Array(repeating: empty, count: Self.corners.count)))
        part.castsShadows = false
        // After everything else, the rain included.
        part.renderLayer = .foreground
        material = ShaderMaterial(
            shaderID: Self.id, fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Shade",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "screen_shade", library: library))
    }

    /// - Parameters:
    ///   - levels: How many of its 31 levels red, green and blue lose.
    ///   - brightness: What the brightness screen adds to every pixel afterwards, of 255. Nothing gets darker than it.
    ///   - view: In the renderer's space.
    func update(levels: SIMD3<Int>, brightness: Float = 0, view: CameraView) {
        node.isVisible = levels != .zero
        guard levels != .zero else { return }

        let center = view.point(at: [0, 0, Self.distance])
        part.mesh.mutateVertices { vertices in
            for (index, corner) in Self.corners.enumerated() {
                let point = center + (view.pictureRight * corner.x + view.pictureUp * corner.y) * Self.reach
                vertices[index].position = Vector3(point.x, point.y, point.z)
            }
        }
        material.parameters.vector0 = SIMD4(SIMD3<Float>(levels), (max(0, brightness - 4) / 8).rounded(.down))
    }
}
