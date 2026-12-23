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

    private static let constants = """
        constant float3 towardSky = float3(\(towardSky.x), \(towardSky.y), \(towardSky.z));
        constant float shadowDepth = \(shadowDepth);
        constant float2 actorShade = float2(\(actorShade.x), \(actorShade.y));
        constant float2 streetShade = float2(\(streetShade.x), \(streetShade.y));
        """

    /// Compiling takes a moment, so ``Stage`` waits until the mode is first chosen.
    @MainActor static func register(on renderer: MetalRenderer, shaders: SurfaceShaders) throws {
        let header = try ShaderMaterialSourceSupport.inlinedSurfaceShaderHeader() + "\n" + constants
        let source = try OpeningFog.source(header: header, fragment: "LitStreet", shaders: shaders)
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: id, fragmentFunctionName: "lit_street_surface", library: library))
    }

    /// Chooses between the PS1 fog and the engine's, which ``LightingMode/enhanced`` uses.
    @MainActor static func setDistanceFog(_ enabled: Bool, on material: ShaderMaterial) {
        material.parameters.vector3.z = enabled ? 1 : 0
    }

    /// The vectors this shader reads after the ones of ``OpeningFog``.
    static func parameters(actor: Bool) -> [SIMD4<Float>] {
        // The light of the street, without a lamp. See ``OpeningLight/apply(to:enhanced:masked:)``.
        [SIMD4(0, 0, 0, 1), SIMD4(0, 0, 0, actor ? 1 : 0)]
    }
}
