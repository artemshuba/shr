import AtomicBase
import Metal

/// MAP0_S00 uses WORLD_ENV_PRESETS[1]. The GTE indexes fog by camera Z,
/// in Q8 metres, before the result is written into the display framebuffer.
enum OpeningFog {
    static let color = SIMD3<Float>(108, 100, 116)
    // Mean of the 4x4 PS1 dither pattern after truncation to RGB555.
    static let background = (color - 4) / 248
    // WorldEnvRender_WorldLightingParamSet shifts each Q12 tint by 5,
    // then the light-mode-none path applies the 1.1 world intensity.
    static let tint = SIMD3<Float>(133, 140, 151) / 128
    /// WorldEnvRender_FogDistanceSet, the fog at every sixteenth of its distance.
    static let knots = [0, 0, 38, 76, 94, 112, 133, 153, 176, 189, 209, 220, 230, 240, 245, 250, 255]
    static let ramp: [UInt8] = {
        // Both knots in the first interval are zero, so its special half-step interpolation also yields zero.
        let step = (16 << 13) / Int(13.5 * 256)
        return (0..<128).map { index in
            let q = index * step
            if q >= 4096 { return 255 }
            let i = q >> 8, t = q & 255
            return UInt8((knots[i] * (256 - t) + knots[i + 1] * t) >> 8)
        }
    }()

    static let id = "shr.map0_s00"
    @MainActor static func register(on renderer: MetalRenderer, shaders: SurfaceShaders) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try source(header: header, fragment: "OpeningFog", shaders: shaders)
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "opening_surface", library: library))
    }

    /// Atomic supplies the ABI at runtime. Both lighting paths use the same material
    /// code and PAL ramp, compiled only when the corresponding shader is registered.
    static func source(header: String, fragment: String, shaders: SurfaceShaders) throws -> String {
        try source(header: header, code: shader(fragment), shaders: shaders)
    }

    /// - Parameter code: Follows the functions of the street and can call them.
    static func source(header: String, code: String, shaders: SurfaceShaders = SurfaceShaders()) throws -> String {
        let values = ramp.map(String.init).joined(separator: ",")
        return try [
            header, "constant uchar depthRamp[128] = {\(values)};",
            shaders.source, shader("StreetSurface"), code,
        ].joined(separator: "\n")
    }

    static func shader(_ name: String) throws -> String {
        guard let file = Bundle.module.url(forResource: name, withExtension: "metal", subdirectory: "Shaders")
        else { throw CocoaError(.fileNoSuchFile) }

        return try String(contentsOf: file, encoding: .utf8)
    }

    /// - Parameters:
    ///   - actor: Whether ``LitStreet`` shades it as a body. The original look ignores this.
    ///   - masked: Whether the pixels keep the mask bit. Gfx_FogOverlayQuadDraw adds the fog to a character in a
    ///     packet of its own, which skips such pixels. The distance still darkens them.
    static func material(
        _ original: TextureMaterial, image: TextureAsset, enabled: Bool, actor: Bool = false,
        masked: Bool = false
    ) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id,
            parameters: ShaderMaterialParameters(
                [SIMD4(masked ? .zero : color, enabled ? 1 : 0), SIMD4(tint, original.opacityThreshold)]
                    + LitStreet.parameters(actor: actor)), textures: [.generated(image, colorEncoding: .linear)],
            fallbackSurface: original.surface,
            fallbackLightingEnabled: false, nonRasterFallback: original, cullMode: original.cullMode)
    }
}
