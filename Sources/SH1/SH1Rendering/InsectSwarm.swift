import AtomicBase
import Metal
import SH1Assets
import SH1Game
import SHCore
import simd

/// The moths and ground insects of ``AlleyInsects`` as the sprites of func_800CD8E8 and func_800CE02C.
@MainActor
final class InsectSwarm {
    private static let id = "shr.map0_s00.insects"
    /// A sprite is this many pixels wide right at the camera, and one less for every quarter of a metre.
    private static let largest = 16, smallest = 3
    private static let stepsPerMetre: Float = 4
    /// The nearest depth in metres that the ordering table takes: anything for a moth, 1 m for the others.
    private static let nearest: [Insect.Kind: Float] = [.moth: 1.0 / 32, .crawler: 1]
    /// The picture is this many lines high.
    private static let logicalLines: Float = 256
    /// Sprites with this color show their picture as it is.
    private static let neutral: Float = 128
    private static let white: Float = 248
    /// The original sorts by the middle of a face, so the ground never hides the insects on it. Here they come closer
    /// to the camera along the view, until all of the sprite is this high above the ground. In metres.
    private static let clearance: Float = 0.06

    private let node = Node(name: "Insects")
    private let part: MeshComponent
    private let material: ShaderMaterial

    init(parent: Node, sprites: InsectSprites) {
        let count = (AlleyInsects.moths + AlleyInsects.crawlers) * 6
        part = MeshComponent(
            mesh: Mesh(vertices: Array(repeating: Vertex(position: .zero, color: .zero, uv: .zero), count: count)))
        part.castsShadows = false
        let image = TextureAsset(width: sprites.width, height: sprites.height, bytes: sprites.rgba)
        material = ShaderMaterial(
            shaderID: Self.id, textures: [.generated(image, colorEncoding: .linear)],
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        part.material = material
        node.addComponent(part)
        node.isVisible = false
        parent.addChild(node)
        ShaderWarmup.add([Self.id], to: parent)
    }

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(
            header: header + "\n" + CombatPalette.kernel + CombatPalette.display, fragment: "Insects",
            shaders: SurfaceShaders())
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "insect_surface", library: library))
    }

    /// - Parameters:
    ///   - view: On the map, where the insects are.
    ///   - origin: The renderer's origin on the map.
    func update(_ insects: [Insect], view: CameraView, origin: SIMD3<Float>, fov: Float, light: OpeningLight) {
        node.isVisible = !insects.isEmpty
        guard !insects.isEmpty else { return }

        material.parameters.vector0.x = light.lift / Self.white
        let pixel = 2 * tan(fov * .pi / 360) / Self.logicalLines
        part.mesh.mutateVertices { vertices in
            for index in 0..<vertices.count / 6 {
                let insect = index < insects.count ? insects[index] : nil
                let depth = insect.map { simd_dot($0.position - view.eye, view.forward) } ?? 0
                guard let insect, depth > Self.nearest[insect.kind] ?? 0 else {
                    for corner in 0..<6 { vertices[index * 6 + corner].position = .zero }
                    continue
                }

                let steps = max(Self.smallest, Self.largest - Int(depth * Self.stepsPerMetre))
                let size = Float(steps) * depth * pixel
                // The point of the insect is the upper left corner of its sprite.
                var corners = [SIMD2<Float>(0, 0), [1, 0], [0, 1], [1, 1]].map {
                    insect.position + (view.right * $0.x - view.up * $0.y) * size
                }
                if insect.kind == .crawler { Self.raise(&corners, eye: view.eye) }
                Self.write(
                    insect, corners: corners.map { $0 - origin },
                    shade: insect.kind == .moth ? light.snow / Self.neutral : 1, to: &vertices, from: index * 6)
            }
        }
    }

    private static func raise(_ corners: inout [SIMD3<Float>], eye: SIMD3<Float>) {
        let lowest = corners.map(\.y).min() ?? 0
        guard eye.y > clearance, lowest < clearance else { return }

        let share = (eye.y - clearance) / (eye.y - lowest)
        corners = corners.map { eye + ($0 - eye) * share }
    }

    private static func write(
        _ insect: Insect, corners: [SIMD3<Float>], shade: Float, to vertices: inout [Vertex], from start: Int
    ) {
        for (index, corner) in [0, 1, 2, 2, 1, 3].enumerated() {
            let point = corners[corner]
            vertices[start + index] = Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(shade, shade, shade),
                uv: Vector2(
                    Float(insect.step + corner % 2) / Float(InsectSprites.steps),
                    Float(insect.kind.rawValue + corner / 2) / Float(InsectSprites.kinds)))
        }
    }
}
