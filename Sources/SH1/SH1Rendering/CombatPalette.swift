import AtomicBase
import Metal

/// PAL BLD.TIM. Page 0x2b adds and 0x4b subtracts in the display's
/// five-bit channels. Resolve the packet sequence in one fragment, using
/// the destination already in tile memory. The host still owns depth.
enum CombatPalette {
    static let id = "shr.map0_s00.combat"
    /// The color of a texel times that of its corner. The right half of the picture adds it to what is behind, and with 1
    /// in the first number of the material the left half does too.
    static let beamID = "shr.combat.beam"
    static let cordID = "shr.combat.cord"

    @MainActor static func register(on renderer: MetalRenderer) throws -> Bool {
        guard renderer.device.supportsFamily(.apple1) else { return false }
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let library = try renderer.device.makeLibrary(source: header + "\n" + kernel + display + fragment, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "combat_surface", library: library))
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: beamID, fragmentFunctionName: "blaster_surface", library: library))
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: cordID, fragmentFunctionName: "starter_cord_surface", library: library))
        return true
    }

    // Keep the Metal test and Atomic's forward pass on the same texel,
    // quantization and saturation operations.
    static let kernel = """
        constant uchar combatDepthRamp[128] = {\(OpeningFog.ramp.map(String.init).joined(separator: ","))};

        inline float3 combat_encode(float3 linear) {
            linear = saturate(linear);
            return select(1.055f * pow(linear, 1.0f / 2.4f) - 0.055f,
                          linear * 12.92f, linear <= 0.0031308f);
        }

        inline float3 combat_decode(float3 rgb) {
            return select(pow((rgb + 0.055f) / 1.055f, 2.4f), rgb / 12.92f, rgb <= 0.04045f);
        }

        inline int3 combat_modulate(float4 texel, int3 rgb) {
            int3 source = int3(round(texel.rgb * 31.0f));
            return min(int3(31), (source * rgb) >> 7);
        }

        // The laser adds BG_ETC rows 104–111. The endpoint triangle
        // uses the opaque row 96. A zero texel leaves the target untouched.
        inline float3 beam_composite(float4 texel, float3 tint, bool additive, float3 background) {
            if (texel.a == 0.0f) return background;
            int3 rgb = combat_modulate(texel, int3(round(tint * 255.0f)));
            if (additive) rgb += int3(round(combat_encode(background) * 31.0f));
            return combat_decode(float3(min(rgb, int3(31))) / 31.0f);
        }

        inline float3 combat_composite(texture2d<float> atlas, uint2 uv, int kind, int intensity,
                                       float depth, bool fog, float3 background) {
            // The vertex carries the selected CLUT in the atlas address.
            // The fog passes always use CLUT 2 at the same local texel.
            float4 texel = atlas.read(uv);
            float4 mask = atlas.read((uv & uint2(255)) + uint2(512,0));
            if (texel.a == 0.0f && (kind == 0 || mask.a == 0.0f)) discard_fragment();
            int3 dst = int3(round(combat_encode(background) * 31.0f));
            if (kind == 0) {
                dst += combat_modulate(texel, int3(48,48,16));
            } else {
                // func_80055A90, preset 1. Fog uses camera Z, Q8 depthShift
                // 12. The offset is 4096 - func_800559A8(13.5 metres).
                uint index = uint(max(0.0f, floor(depth * 8.0f)));
                int ramp = fog ? (index < 128 ? int(combatDepthRamp[index]) : 255) : 0;
                int haze = fog ? min(256, ramp + 256 - int(combatDepthRamp[108])) : 0;
                int3 product = int3(121,128,138) * (intensity << 9);
                int3 colour = min(int3(255), (product + ((-product) >> 12) * (ramp << 4)) >> 16);
                int3 veil = combat_modulate(mask, (int3(108,100,116) * haze) >> 8);
                int3 body = combat_modulate(texel, colour);
                // addPrim prepends. For an unmasked destination the priority
                // packet is present on the sprites, absent on a floor mark.
                if (kind != 3) dst = min(int3(31), dst + veil);
                if (kind == 1) {
                    dst += body;
                } else {
                    dst = max(int3(0), dst - veil - body) + veil;
                }
            }
            return combat_decode(float3(min(dst, int3(31))) / 31.0f);
        }

        // The same packets after preset 3, 6 or 8. No fog color is left to add, so there is no veil, and the blood takes
        // a plain grey instead of the tint. `floor` is the brightness screen, which comes last.
        inline float3 combat_night(texture2d<float> atlas, uint2 uv, int kind, int intensity, int3 tint, int floor,
                                   float3 background) {
            float4 texel = atlas.read(uv);
            if (texel.a == 0.0f) discard_fragment();
            int3 dst = int3(round(combat_encode(background) * 31.0f));
            if (kind == 0) {
                dst += combat_modulate(texel, int3(96,96,64));
            } else if (kind == 1) {
                dst += combat_modulate(texel, (tint * intensity) >> 7);
            } else {
                dst = max(int3(floor), dst - combat_modulate(texel, int3(intensity)));
            }
            return combat_decode(float3(min(dst, int3(31))) / 31.0f);
        }

        // Not in the original. Kind 2 without the rounding, and with a veil that goes before the blood does. The
        // packets above keep the whole veil to the last tick, which leaves pale squares, or lilac ones up close.
        inline float3 combat_fading_blood(texture2d<float> atlas, uint2 uv, int intensity,
                                          float depth, bool fog, float3 background) {
            float4 texel = atlas.read(uv);
            float4 mask = atlas.read((uv & uint2(255)) + uint2(512,0));
            if (texel.a == 0.0f && mask.a == 0.0f) discard_fragment();
            uint index = uint(max(0.0f, floor(depth * 8.0f)));
            float ramp = fog ? (index < 128 ? float(combatDepthRamp[index]) : 255.0f) : 0.0f;
            float haze = fog ? min(256.0f, ramp + 256.0f - float(combatDepthRamp[108])) : 0.0f;
            float strength = float(intensity) / 255.0f;
            float3 shade = min(float3(255), float3(121,128,138) * float(intensity) / 128.0f * (1.0f - ramp / 256.0f));
            float3 body = texel.rgb * shade / 128.0f;
            float3 veil = mask.rgb * float3(108,100,116) / 128.0f * haze / 256.0f * strength * strength;
            return combat_decode(saturate(max(float3(0), combat_encode(background) - body) + veil));
        }
        """

    /// What the display shows for a stored color, so that a shader can blend like the PS1 does.
    static let display = """

        inline float3 combat_display(float3 c, constant ShaderMaterialFrame& frame) {
            if (frame.viewTransformOptions.x < 0.5f) return c;
            c = max(float3(0), c * exp2(clamp(frame.viewTransformOptions.y, -10.0f, 10.0f)));
            int mode = int(round(frame.viewTransformOptions.z));
            if (mode == 1) return c / (1.0f + c);
            if (mode == 2 || mode == 3) {
                float3 curve = c * (2.51f*c + 0.03f) / (c * (2.43f*c + 0.59f) + 0.14f);
                float w = 11.2f;
                float white = w * (2.51f*w + 0.03f) / (w * (2.43f*w + 0.59f) + 0.14f);
                return mode == 3 ? curve / white : curve;
            }
            return c;
        }

        """

    private static let fragment = """

        fragment float4 blaster_surface(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                        constant ShaderMaterialFrame& frame [[buffer(1)]],
                                        constant ShaderMaterialParameters& params [[buffer(5)]],
                                        texture2d<float> atlas [[texture(18)]]) {
            float2 size = float2(atlas.get_width(), atlas.get_height());
            uint2 uv = uint2(clamp(floor(in.uv * size), float2(0), size - 1.0f));
            float4 texel = atlas.read(uv);
            if (texel.a == 0.0f) discard_fragment();
            bool additive = uv.x >= 8 || params.vector0.x > 0.0f;
            float3 rgb = beam_composite(texel, in.color.rgb, additive, combat_display(previous.rgb, frame));
            return float4(atomic_invert_view_transform(rgb, frame), 1.0f);
        }

        // Particle_BeamDraw sets FT4 without the semitransparency bit.
        fragment float4 starter_cord_surface(ShaderMaterialVertex in [[stage_in]],
                                             constant ShaderMaterialFrame& frame [[buffer(1)]],
                                             constant ShaderMaterialParameters& params [[buffer(5)]],
                                             texture2d<float> atlas [[texture(18)]]) {
            uint2 uv = uint2(clamp(floor(in.uv * float2(16,8)), float2(0), float2(15,7)));
            float4 texel = atlas.read(uv);
            if (texel.a == 0.0f) discard_fragment();
            float3 rgb = beam_composite(texel, in.color.rgb, false, float3(0));
            if (params.vector0.x > 0.0f) rgb = combat_decode(saturate(combat_encode(rgb) + params.vector0.x));
            return float4(atomic_invert_view_transform(rgb, frame), 1.0f);
        }

        fragment float4 combat_surface(ShaderMaterialVertex in [[stage_in]], float4 previous [[color(0)]],
                                        constant ShaderMaterialFrame& frame [[buffer(1)]],
                                        constant ShaderMaterialParameters& params [[buffer(5)]],
                                        texture2d<float> atlas [[texture(18)]]) {
            float depth = (frame.viewProj * float4(in.worldPos, 1)).w;
            uint2 uv = uint2(clamp(floor(in.uv * 1024.0f), 0.0f, 1023.0f));
            int kind = int(round(in.color.x * 3.0f));
            int intensity = int(round(in.color.y * 255.0f));
            float3 target = combat_display(previous.rgb, frame);
            bool fog = in.color.z > 0.5f;
            int night = int(params.vector0.y);
            if (night > 0) {
                float3 rgb = combat_night(atlas, uv, kind, intensity, int3(params.vector1.xyz), night - 1, target);
                return float4(atomic_invert_view_transform(rgb, frame), 1.0f);
            }
            float3 rgb = kind == 2 && params.vector0.x > 0.5f
                ? combat_fading_blood(atlas, uv, intensity, depth, fog, target)
                : combat_composite(atlas, uv, kind, intensity, depth, fog, target);
            return float4(atomic_invert_view_transform(rgb, frame), 1.0f);
        }
        """
}
