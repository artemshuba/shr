import AtomicBase
import Metal
import SHRendering

/// MAP0_S00 uses WORLD_ENV_PRESETS[1]. The GTE indexes fog by camera Z,
/// in Q8 metres, before the result is written into the display framebuffer.
enum OpeningFog {
    static let color = OpeningLight.street.fog
    static let background = OpeningLight.street.background
    static let tint = OpeningLight.street.tint
    static let ramp: [UInt8] = {
        // WorldEnvRender_FogDistanceSet. Both knots in the first interval
        // are zero, so its special half-step interpolation also yields zero.
        let knots = [0, 0, 38, 76, 94, 112, 133, 153, 176, 189, 209, 220, 230, 240, 245, 250, 255]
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
    @MainActor static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let source = try source(header: header, fragment: "OpeningFog")
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "opening_surface",
                vertexFunctionName: "opening_vertex", library: library))
    }

    /// Atomic supplies the ABI at runtime. Both lighting paths use the same material
    /// code and PAL ramp, compiled only when the corresponding shader is registered.
    static func source(header: String, fragment: String) throws -> String {
        func shader(_ name: String) throws -> String {
            guard let file = Bundle.module.url(forResource: name, withExtension: "metal", subdirectory: "Shaders")
            else { throw CocoaError(.fileNoSuchFile) }
            return try String(contentsOf: file, encoding: .utf8)
        }
        let values = ramp.map(String.init).joined(separator: ",")
        return try [
            header, LayeredMaterial.shaderSource(), "constant uchar depthRamp[128] = {\(values)};",
            shader("StreetSilt"), shader("StreetSurface"), shader(fragment),
        ].joined(separator: "\n")
    }

    /// - Parameter actor: Whether ``LitStreet`` shades it as a body. The original look ignores this.
    static func material(
        _ original: TextureMaterial, image: TextureAsset, enabled: Bool, actor: Bool = false
    ) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id,
            parameters: ShaderMaterialParameters(
                [SIMD4(color, enabled ? 1 : 0), SIMD4(tint, original.opacityThreshold)]
                    + LitStreet.parameters(actor: actor)), textures: [.generated(image, colorEncoding: .linear)],
            fallbackSurface: original.surface,
            fallbackLightingEnabled: false, nonRasterFallback: original, cullMode: original.cullMode)
    }
}
