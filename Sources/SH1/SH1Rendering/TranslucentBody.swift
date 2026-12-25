import AtomicBase
import Foundation
import Metal
import SHRendering

/// A character whose packets subtract its texture from the picture behind it, like the Stalker.
///
/// CHARA_FILE_INFOS gives it BlendMode_Subtractive, and every texel of its CLUTs has the STP bit. So nothing covers
/// the background, each face in front of another darkens it again, and the fog quad around the character skips
/// its pixels. The fog only takes the tint away. See func_8005AC50 and func_8005A42C.
enum TranslucentBody {
    static let id = "shr.combat.body"

    private static let fragment = """

        // The mean of the 4x4 dither after truncation to RGB555, as in opening_linear.
        inline float3 body_shade(float3 texel, float3 tint, float fog) {
            return max(texel * 248.0f * tint * (1.0f - fog) - 4.0f, 0.0f) / 248.0f;
        }

        inline float3 body_composite(float3 shade, float3 background) {
            return combat_decode(max(combat_encode(background) - shade, 0.0f));
        }

        inline float3 body_fragment_shade(ShaderMaterialVertex in, constant ShaderMaterialFrame& frame,
                                          constant ShaderMaterialParameters& params,
                                          texture2d<float> atlas, sampler textureSampler) {
            float4 texel = atlas.sample(textureSampler, in.uv);
            if (texel.a < params.vector1.w) discard_fragment();
            float depth = clamp((frame.viewProj * float4(in.worldPos, 1)).w * 8.0f, 0.0f, 127.0f);
            int index = int(depth);
            float fog = mix(float(combatDepthRamp[index]), float(combatDepthRamp[min(index + 1, 127)]), fract(depth));
            return body_shade(texel.rgb, params.vector1.xyz * params.vector0.x, fog * params.vector0.w / 255.0f);
        }

        #if READS_TARGET
        fragment float4 body_surface(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                     constant ShaderMaterialFrame& frame [[buffer(1)]],
                                     constant ShaderMaterialParameters& params [[buffer(5)]],
                                     texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
            float3 shade = body_fragment_shade(in, frame, params, atlas, textureSampler);
            float3 rgb = body_composite(shade, combat_display(previous.rgb, frame));
            return float4(atomic_invert_view_transform(rgb, frame), 1.0f);
        }
        #else
        // Other GPUs cannot read the target. Ordinary blending with black comes close on a bright background.
        fragment float4 body_surface(ShaderMaterialVertex in [[stage_in]],
                                     constant ShaderMaterialFrame& frame [[buffer(1)]],
                                     constant ShaderMaterialParameters& params [[buffer(5)]],
                                     texture2d<float> atlas [[texture(18)]], sampler textureSampler [[sampler(0)]]) {
            float3 shade = body_fragment_shade(in, frame, params, atlas, textureSampler);
            return float4(0.0f, 0.0f, 0.0f, max3(shade.r, shade.g, shade.b));
        }
        #endif
        """

    @MainActor static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let readsTarget = "#define READS_TARGET \(renderer.device.supportsFamily(.apple1) ? 1 : 0)\n"
        let source = [readsTarget, header, CombatPalette.kernel, CombatPalette.display, fragment]
        let library = try renderer.device.makeLibrary(source: source.joined(separator: "\n"), options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "body_surface", library: library))
    }

    /// The same in every lighting mode, because a body that covers nothing has no surface to light, so
    /// ``Stage/setLighting(_:)`` leaves it alone. The original skips faces that look away.
    static func material(image: TextureAsset, fog: Bool, opacityThreshold: Float) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id,
            parameters: ShaderMaterialParameters([
                SIMD4(1, 0, 0, fog ? 1 : 0), SIMD4(OpeningFog.tint, opacityThreshold),
            ]),
            textures: [.generated(image, colorEncoding: .linear)], fallbackLightingEnabled: false,
            rasterBlendMode: .alphaBlend, cullMode: .back)
    }

    /// - Parameters:
    ///   - fade: How much of the body is gone, from 0 to 1.
    ///   - isGlowing: Whether the material is on the solid faces of a glowing body, which get dark with the others.
    @MainActor static func setFade(_ fade: Float, on material: (any Material)?, isGlowing: Bool = false) {
        let night: [NightStreet.Surface] = [.translucentBody, .glow] + (isGlowing ? [.body] : [])
        guard let shader = material as? ShaderMaterial,
            shader.shaderID == id || night.map(\.rawValue).contains(shader.shaderID),
            shader.parameters.vector0.x != 1 - fade
        else { return }

        shader.parameters.vector0.x = 1 - fade
    }
}
