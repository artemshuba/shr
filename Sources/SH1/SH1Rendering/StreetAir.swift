import AtomicBase
import Metal
import SHRendering
import simd

/// One transparent layer over the street that gives the fog the color of the sky behind it.
///
/// The engine's distance fog has a single color, so a bright sky would outline every building that the fog should
/// hide. This layer reads the scene depth and turns the fogged share of each pixel into the sky in that direction.
/// Only live frames have that depth. A still keeps the flat fog.
@MainActor
final class StreetAir {
    private static let id = "shr.map0_s00.air"
    /// In metres ahead of the camera. Everything else transparent is nearer, so it draws over this layer.
    private static let distance: Float = 60

    var isVisible: Bool {
        get { node.isVisible }
        set { node.isVisible = newValue }
    }

    private let node = Node(name: "Street air")
    private let material: ShaderMaterial

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let library = try renderer.device.makeLibrary(
            source: OpeningFog.source(header: header, fragment: "StreetAir"), options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "street_air", vertexFunctionName: "street_air_screen",
                library: library))
    }

    init(camera: Node) {
        material = ShaderMaterial(
            shaderID: Self.id, parameters: ShaderMaterialParameters(StreetAtmosphere.airParameters(under: .street)),
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
        let corners: [Vector2] = [
            Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1),
        ]
        let part = MeshComponent(
            mesh: Mesh(
                vertices: corners.map {
                    Vertex(position: Vector3($0.x, $0.y, -Self.distance), color: Vector3(1, 1, 1), uv: $0)
                }))
        part.material = material
        part.castsShadows = false
        node.addComponent(part)
        camera.addChild(node)
    }

    func setLight(_ light: OpeningLight) {
        material.parameters = ShaderMaterialParameters(StreetAtmosphere.airParameters(under: light))
    }

    func remove() { node.removeFromParent() }
}
