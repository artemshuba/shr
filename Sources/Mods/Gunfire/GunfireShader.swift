import AtomicBase
import Metal
import SH1Rendering

/// Smoke and muzzle flames, as quads of one mesh that is sorted from the back to the front.
///
/// `uv` runs over the quad from 0 to 1. `uv1.y` is the ``Look``. For smoke, `color` is the light on it in linear
/// values and `uv1.x` the opacity. The fraction of the look says how far the puff has come apart. For a flame, `color`
/// holds the seed, the age from 0 to 1 and nothing, and `uv1.x` is the strength.
enum GunfireShader {
    enum Look {
        /// A flame along its barrel, from the left of the quad to its right.
        static let jet: Float = -1
        /// The ragged star around the muzzle.
        static let burst: Float = -2
        /// The glow in the air around both.
        static let glow: Float = -3
        /// The seeds of the puffs count from here. Each one is a different cut of the noise.
        static let smoke: Float = 1
        /// How many seeds there are.
        static let seeds = 256
    }

    static let id = "shr.combat.gunfire"

    @MainActor static func register(on renderer: MetalRenderer) throws {
        let source = try StreetScene.shaderSource(ModShader.source("Gunfire"))
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(shaderID: id, fragmentFunctionName: "gunfire_surface", library: library))
    }
}
