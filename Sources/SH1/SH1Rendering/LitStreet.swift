import AtomicBase
import Metal
import simd

/// ``OpeningFog``'s surface under Atomic's lights. This is an enhancement, not original behavior.
///
/// The authored color stays the base. The sky only darkens it in shadow, so what the textures already paint
/// is not shaded twice. Muzzle flashes add their light, and the PS1 fog covers the result.
enum LitStreet {
    enum LightingError: Error { case unavailable }

    static let id = "shr.map0_s00.lit"

    /// Toward the brightest part of the overcast sky. Leaning away from the vertical gives upright bodies a
    /// light and a dark side.
    static let towardSky = simd_normalize(SIMD3<Float>(-0.35, 1, 0.45))
    /// How much of the color a shadow takes away. The fog scatters the rest of the light around its caster.
    private static let shadowDepth: Float = 0.55
    /// Color multipliers for a surface turned away from the sky and one facing it. They average close to one.
    private static let actorShade = SIMD2<Float>(0.62, 1.2)
    /// Walls and roads keep the shading painted in their textures.
    private static let streetShade = SIMD2<Float>(1, 1)

    /// Compiling takes a moment, so ``Stage`` waits until the mode is first chosen.
    @MainActor static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.inlinedSurfaceShaderHeader()
        let source = [header, OpeningFog.shared, fragment].joined(separator: "\n")
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "lit_street_surface", library: library))
    }

    /// The vectors this shader reads after the ones of ``OpeningFog``.
    static func parameters(actor: Bool) -> [SIMD4<Float>] {
        let shade = actor ? actorShade : streetShade
        return [SIMD4(towardSky, shadowDepth), SIMD4(shade.x, shade.y, 0, 0)]
    }

    private static let fragment = """
        // Some of the disc's normals, a fifth of the Groaner's faces, lie on the inner side of the surface.
        // Mirror those to the side on screen. The change is continuous where a smoothed normal crosses over.
        inline float3 lit_normal(ShaderMaterialVertex in, float3 eye) {
            float3 normal = normalize(in.normal);
            float3 face = normalize(cross(dfdx(in.worldPos), dfdy(in.worldPos)));
            face = dot(face, eye - in.worldPos) < 0.0f ? -face : face;
            return normalize(normal - 2.0f * min(dot(normal, face), 0.0f) * face);
        }

        fragment float4 lit_street_surface(ShaderMaterialVertex in [[stage_in]],
                                           constant ShaderMaterialParameters& params [[buffer(5)]],
                                           texture2d<float> atlas [[texture(18)]]
                                           ATOMIC_SURFACE_LIGHTING_BINDINGS) {
            float4 texel = atlas.sample(textureSampler, in.uv);
            if (texel.a < params.vector1.w) discard_fragment();

            // The leading fields of both views of buffer 1 are the same.
            constant ShaderMaterialFrame& view = reinterpret_cast<constant ShaderMaterialFrame&>(frame);
            float3 normal = lit_normal(in, frame.cameraPositionAndTime.xyz);
            float3 sky = params.vector2.xyz;
            float facing = dot(normal, sky);
            float visible = directional_shadow_visibility(in.worldPos, shadowTexture, shadowSampler, frame,
                                                          normal, sky, in.position.xy);
            // Hard shadows have no filter radius. The map still blurs their edge over its texels, so narrow it.
            if (frame.shadowParameters.y <= 0.0f) visible = smoothstep(0.35f, 0.65f, visible);
            // A surface edge-on to the sky has little of its light to lose, and its depth is least certain.
            float shadow = params.vector2.w * (1.0f - visible) * smoothstep(0.0f, 0.4f, facing);
            float light = mix(params.vector3.x, params.vector3.y, facing * 0.5f + 0.5f) * (1.0f - shadow);

            float fog = opening_fog(in.worldPos, view, params);
            float3 surface = texel.rgb * 248.0f * params.vector1.xyz * light * (1.0f - fog);
            float3 color = opening_linear(surface, params.vector0.xyz * fog);

            float3 albedo = opening_linear(texel.rgb * 248.0f, float3(0.0f));
            float3 unusedSum;
            float3 flash = additive_light_overlay(albedo, normal, in.worldPos, in.position, 1.0f, frame, lights,
                                                  lightTileHeaders, lightTileIndices, pointShadowTexture,
                                                  spotShadowTexture, rtShadowMask, textureSampler, shadowSampler,
                                                  material.attenuation.w, unusedSum);
            color = saturate(color + flash * (1.0f - fog));
            return float4(atomic_invert_view_transform(color, view), 1.0f);
        }
        """
}
