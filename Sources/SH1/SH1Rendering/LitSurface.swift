import AtomicBase
import Metal

/// The looks that a mod draws inside the shader of the street, under the lights of Enhanced. They get the light of
/// ``Stage/litTexture(_:hasHoles:)``, like the textures of the disc around them.
@MainActor
enum LitSurface {
    static let id = "shr.surface.lit"
    /// Draws them in the dark rooms of ``LampRoom``.
    static let lampID = "shr.surface.lamp"

    private static let constants = """
        constant float3 lampColor = float3(\(StreetLights.lampColor.x), \(StreetLights.lampColor.y), \
        \(StreetLights.lampColor.z));
        """

    /// Compiling takes a moment, so ``Stage`` waits until Enhanced is first chosen.
    static func register(on renderer: MetalRenderer, shaders: SurfaceShaders) throws {
        let library = try library(on: renderer, shaders: shaders)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "lit_surface", library: library))
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: lampID, fragmentFunctionName: "lamp_room_surface", library: library))
    }

    /// - Parameter shaders: What the mods draw. Without them, the surfaces show the textures of the disc.
    static func library(on renderer: MetalRenderer, shaders: SurfaceShaders = SurfaceShaders()) throws -> MTLLibrary {
        let header = try ShaderMaterialSourceSupport.inlinedSurfaceShaderHeader() + "\n" + constants
        let source = try OpeningFog.source(header: header, fragment: "LitSurface", shaders: shaders)
        return try renderer.device.makeLibrary(source: source, options: nil)
    }
}
