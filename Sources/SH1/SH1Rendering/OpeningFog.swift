import AtomicBase
import Metal

/// MAP0_S00 uses WORLD_ENV_PRESETS[1]. The GTE indexes fog by camera Z,
/// in Q8 metres, before the result is written into the display framebuffer.
enum OpeningFog {
    static let color = SIMD3<Float>(108, 100, 116)
    // Mean of the 4x4 PS1 dither pattern after truncation to RGB555.
    static let background = (color - 4) / 248
    static let ramp: [UInt8] = {
        // WorldEnvRender_FogDistanceSet. Both knots in the first interval
        // are zero, so its special half-step interpolation also yields zero.
        let knots = [0, 0, 38, 76, 94, 112, 133, 153, 176, 189, 209, 220, 230, 240, 245, 250, 255]
        let step = (16 << 13) / Int(13.5 * 256)
        return (0..<128).map { index in
            let q = index * step
            if q >= 4096 { return 255 }
            let i = q >> 8, t = q & 255
            return UInt8((knots[i] * (256 - t) + knots[i + 1] * t) >> 8)
        }
    }()

    static let id = "shr.map0_s00"
    @MainActor static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let library = try renderer.device.makeLibrary(source: header + "\n" + shared + "\n" + fragment, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "opening_surface", library: library))
    }

    /// The fog ramp and the PS1 blend, also used by ``LitStreet``.
    static let shared = """
        constant uchar depthRamp[128] = {\(ramp.map(String.init).joined(separator: ","))};

        inline float opening_fog(float3 position, constant ShaderMaterialFrame& frame,
                                 constant ShaderMaterialParameters& params) {
            // Perspective clip W is forward depth. Interpolate adjacent
            // entries for continuous movement at native display resolution.
            float z = (frame.viewProj * float4(position, 1)).w;
            float sample = clamp(z * 8.0f, 0.0f, 127.0f);
            int i = int(sample);
            return mix(float(depthRamp[i]), float(depthRamp[min(i + 1, 127)]),
                       fract(sample)) * (params.vector0.w / 255.0f);
        }

        inline float3 opening_linear(float3 surface, float3 haze) {
            // The PS1 adds the modulated texture and a Gouraud fog polygon
            // after quantizing each pass. Average the 16 dither phases instead
            // of imposing a screen-space pixel grid. In 8-bit units this is
            // max(c - 4, 0), with white at 31 * 8. TIMs are UNORM RGB555.
            float3 rgb = saturate((max(surface - 4.0f, 0.0f) + max(haze - 4.0f, 0.0f)) / 248.0f);
            // Do the PS1 blend in display RGB. Decode exactly once for
            // Atomic's linear output before its final sRGB conversion.
            return select(pow((rgb + 0.055f) / 1.055f, 2.4f), rgb / 12.92f, rgb <= 0.04045f);
        }
        """

    private static let fragment = """
        fragment float4 opening_surface(ShaderMaterialVertex in [[stage_in]],
                                        constant ShaderMaterialFrame& frame [[buffer(1)]],
                                        constant ShaderMaterialParameters& params [[buffer(5)]],
                                        texture2d<float> atlas [[texture(18)]],
                                        sampler textureSampler [[sampler(0)]]) {
            float4 texel = atlas.sample(textureSampler, in.uv);
            if (texel.a < params.vector1.w) discard_fragment();

            float fog = opening_fog(in.worldPos, frame, params);
            float3 surface = texel.rgb * 248.0f * params.vector1.xyz * (1.0f - fog);
            float3 linear = opening_linear(surface, params.vector0.xyz * fog);
            return float4(atomic_invert_view_transform(linear, frame), 1.0f);
        }
        """

    /// - Parameter actor: Whether ``LitStreet`` shades it as a body. The original look ignores this.
    static func material(
        _ original: TextureMaterial, image: TextureAsset, enabled: Bool, actor: Bool = false
    ) -> ShaderMaterial {
        // WorldEnvRender_WorldLightingParamSet shifts each Q12 tint by 5,
        // then the light-mode-none path applies the 1.1 world intensity.
        let tint = SIMD3<Float>(133, 140, 151) / 128
        return ShaderMaterial(
            shaderID: id,
            parameters: ShaderMaterialParameters(
                [SIMD4(color, enabled ? 1 : 0), SIMD4(tint, original.opacityThreshold)]
                    + LitStreet.parameters(actor: actor)), textures: [.generated(image, colorEncoding: .linear)],
            fallbackSurface: original.surface,
            fallbackLightingEnabled: false, nonRasterFallback: original, cullMode: original.cullMode)
    }
}
