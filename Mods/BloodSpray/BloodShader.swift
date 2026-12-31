import AtomicBase
import Metal
import SH1Rendering

/// Blood in the air, as quads of one mesh that is sorted from the back to the front.
///
/// `uv` runs over the quad from 0 to 1, `color` is the lit blood in linear values and `uv1.x` the opacity. `uv1.y` is
/// the ``Look`` plus a seed, and its fraction the age from 0 to 1.
enum BloodShader {
    enum Look {
        /// A drop along its flight, from the tail at the left to the head at the right.
        static let drop: Float = 0
        /// A sheet of blood that tears apart.
        static let splash: Float = 1000
        /// The finest drops, which look like a haze.
        static let mist: Float = 2000
        /// How many seeds each one has.
        static let seeds = 256
    }

    static let id = "shr.combat.blood"

    @MainActor static func register(on renderer: MetalRenderer) throws {
        let source = try StreetScene.shaderSource(ModShader.source("Blood"))
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "blood_surface", library: library))
    }
}
