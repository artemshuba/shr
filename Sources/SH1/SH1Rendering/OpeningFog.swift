import AtomicBase
import Metal

/// The streets of the old town, MAP0_S00 and MAP2_S00, and the café between them, MAP0_S01, use WORLD_ENV_PRESETS[1].
/// The GTE indexes fog by camera Z, in Q8 metres, before the result is written into the display framebuffer.
enum OpeningFog {
    static let color = OpeningLight.street.fog
    static let background = OpeningLight.street.background
    static let tint = OpeningLight.street.tint
    /// WorldEnvRender_FogDistanceSet, the fog at every sixteenth of its distance.
    static let knots = [0, 0, 38, 76, 94, 112, 133, 153, 176, 189, 209, 220, 230, 240, 245, 250, 255]
    static let ramp: [UInt8] = {
        // Both knots in the first interval are zero, so its special half-step interpolation also yields zero.
        let step = rampStep(distance: EnvironmentPreset.street.distance)
        return (0..<128).map { index in
            let q = index * Int(step)
            if q >= 4096 { return 255 }
            let i = q >> 8, t = q & 255
            return UInt8((knots[i] * (256 - t) + knots[i + 1] * t) >> 8)
        }
    }()

    /// How far each eighth of a metre moves along the Q12 ramp when the fog closes at `distance`, in Q12 metres.
    /// Past 16 m the PS1 doubles the depth of a table entry, so its step counts for half as much.
    static func rampStep(distance: Int) -> Float {
        let distance = distance >> 4
        let shift = Int.bitWidth - (distance - 1).leadingZeroBitCount
        return Float((16 << (shift + 1)) / distance) * 4096 / Float(1 << shift)
    }

    static let id = "shr.map0_s00"
    /// - Parameter id: Names the shader with these additions.
    @MainActor static func register(
        on renderer: MetalRenderer, id: String = Self.id, shaders: SurfaceShaders
    ) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try source(header: header, fragment: "OpeningFog", shaders: shaders)
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "opening_surface",
                vertexFunctionName: "opening_vertex", library: library))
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
        // Covers the street until the shader is ready. The engine's own surface is white.
        var waiting = original.surface
        waiting.baseColor = .zero

        return ShaderMaterial(
            shaderID: id,
            parameters: ShaderMaterialParameters(
                [SIMD4(masked ? .zero : color, enabled ? 1 : 0), SIMD4(tint, original.opacityThreshold)]
                    + LitStreet.parameters(actor: actor)), textures: [.generated(image, colorEncoding: .linear)],
            fallbackSurface: waiting,
            fallbackLightingEnabled: false, nonRasterFallback: original, cullMode: original.cullMode)
    }
}
