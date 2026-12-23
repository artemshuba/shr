import AtomicBase
import Metal

/// Dust, chips and sparks under the PS1 fog of ``OpeningFog``.
///
/// `color` is the display color. `uv1.x` is the opacity and `uv1.y` the ``Look``.
enum ImpactShader {
    enum Look: Float {
        case chip = 0
        /// Has a round, soft edge.
        case dust = 1
        /// Glows through most of the fog.
        case spark = 2
    }

    static let id = "shr.map0_s00.impact"

    @MainActor static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try OpeningFog.source(header: header, fragment: "Impact")
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "impact_surface", library: library))
    }

    @MainActor static func material(fog: Bool) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id, parameters: ShaderMaterialParameters([SIMD4(OpeningFog.color, fog ? 1 : 0)]),
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
    }
}
