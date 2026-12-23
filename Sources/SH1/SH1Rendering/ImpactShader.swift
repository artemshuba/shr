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
        let source = [header, OpeningFog.shared, fragment].joined(separator: "\n")
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "impact_surface", library: library))
    }

    @MainActor static func material(fog: Bool) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id, parameters: ShaderMaterialParameters([SIMD4(OpeningFog.color, fog ? 1 : 0)]),
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
    }

    private static let fragment = """
        fragment float4 impact_surface(ShaderMaterialVertex in [[stage_in]],
                                       constant ShaderMaterialFrame& frame [[buffer(1)]],
                                       constant ShaderMaterialParameters& params [[buffer(5)]]) {
            float edge = 1.0f - smoothstep(0.1f, 1.0f, length(in.uv * 2.0f - 1.0f));
            bool dust = in.uv1.y > 0.5f && in.uv1.y < 1.5f;
            float alpha = in.uv1.x * (dust ? edge : 1.0f);
            if (alpha < 0.004f) discard_fragment();

            float fog = opening_fog(in.worldPos, frame, params) * (in.uv1.y > 1.5f ? 0.3f : 1.0f);
            float3 color = opening_linear(in.color * 248.0f * (1.0f - fog), params.vector0.xyz * fog);
            return float4(atomic_invert_view_transform(color, frame), alpha);
        }
        """
}
