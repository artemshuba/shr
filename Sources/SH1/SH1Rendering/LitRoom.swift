import AtomicBase
import Metal
import simd

/// The surfaces and characters of a room under the lights of a ``RoomLighting``. This is an enhancement, not original
/// behavior.
enum LitRoom {
    /// How a surface returns the light.
    struct Finish {
        /// Between a mirror at 0 and chalk at 1.
        let roughness: Float
        /// The strength of its reflection, where 1 is that of plastic.
        let specular: Float
        /// Whether the texture holds light of the room. That of a character does not.
        var isPainted = true

        static let matte = Finish(roughness: 0.85, specular: 0.35)
        /// The disc smooths normals around hems and cuffs, and a reflection would shine there as a rim.
        static let cloth = Finish(roughness: 1, specular: 0, isPainted: false)
    }

    /// ``RoomProbes`` for the graphics chip.
    struct Light {
        let probes: RoomProbes
        let low: SIMD3<Float>
        let counts: SIMD3<Int>
        let textures: [TextureReference]

        init(_ probes: RoomProbes) {
            self.probes = probes
            low = probes.low
            counts = probes.counts
            textures = probes.textures().map { .generated($0, colorEncoding: .linear) }
        }
    }

    static let id = "shr.map0_s01.lit"

    /// Compiling takes a moment, so ``Stage`` waits until the mode is first chosen.
    @MainActor static func register(on renderer: MetalRenderer, shaders: SurfaceShaders) throws {
        let header = try ShaderMaterialSourceSupport.inlinedSurfaceShaderHeader()
        let source = try OpeningFog.source(header: header, fragment: "LitRoom", shaders: shaders)
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "lit_room_surface", library: library))
    }

    /// Fills the second texture of a material that has only one.
    private static let blank = TextureReference.generated(
        .rgba8Unorm(width: 1, height: 1, bytes: [255, 255, 255, 255]), colorEncoding: .linear)

    /// Gives a material what only this shader reads. The vectors 5 to 11 and the last two textures belong to it here.
    @MainActor static func prepare(
        _ material: ShaderMaterial, for lighting: RoomLighting, light: Light, finish: Finish, origin: SIMD3<Float>
    ) {
        let counts = light.counts
        material.parameters.vector5 = SIMD4(light.low - origin, 1 / RoomProbes.spacing)
        material.parameters.vector6 = SIMD4(Float(counts.x), Float(counts.y), Float(counts.z), 0)
        material.parameters.vector7 = SIMD4(
            finish.roughness, finish.specular, finish.isPainted ? lighting.unpainting : 0, 0)
        guard material.textures.count < 3 else { return }

        if material.textures.count == 1 { material.textures.append(blank) }
        material.textures += light.textures
    }

    @MainActor static func shade(_ material: ShaderMaterial, by shades: [RoomShade]) {
        let shades = shades.prefix(RoomShade.limit).map(\.vector)
        let vectors = shades + Array(repeating: RoomShade.none, count: RoomShade.limit - shades.count)
        var parameters = material.parameters
        parameters.vector8 = vectors[0]
        parameters.vector9 = vectors[1]
        parameters.vector10 = vectors[2]
        parameters.vector11 = vectors[3]
        if parameters != material.parameters { material.parameters = parameters }
    }

    static func fog(_ haze: RoomLighting.Haze, enabled: Bool) -> RendererFogSettings {
        RendererFogSettings(
            isEnabled: enabled, color: Vector3(haze.color.x, haze.color.y, haze.color.z), density: haze.density,
            startDistance: haze.start)
    }
}
