import AtomicBase
import Metal

/// The boiler room itself in Enhanced, drawn by `pit_surface` in PitSurface.metal under the lights of ``PitLights``.
@MainActor
enum PitSurface {
    static let id = "shr.map1_s05.lit"

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.inlinedSurfaceShaderHeader()
        let library = try renderer.device.makeLibrary(
            source: header + "\n" + OpeningFog.shader("PitSurface"), options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "pit_surface", library: library))
    }
}
