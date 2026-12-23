import AtomicBase

/// A layer that a mod draws over the surfaces of the street, inside their own shader. It can follow the grain of a
/// detailed surface and takes its shadows and fog.
///
/// Surfaces with a standard material, such as a ``SurfaceLook`` with one, show no layer. A material has room for one.
package struct SurfaceLayer: Sendable {
    /// What a layer shows in one location.
    package struct Content {
        let map: TextureReference
        let first, second: SIMD4<Float>

        /// - Parameters:
        ///   - map: The texture that the shader receives.
        ///   - first: Reaches the shader as `vector12`. Both vectors are zero while the layer is off.
        ///   - second: Reaches the shader as `vector13`.
        package init(map: TextureReference, first: SIMD4<Float>, second: SIMD4<Float>) {
            self.map = map
            self.first = first
            self.second = second
        }
    }

    /// The picture of a surface, its detail and its wear come before the map of the layer.
    private static let slot = 3

    let function, source: String

    /// - Parameters:
    ///   - function: The name of the Metal function in `source` that returns the new display color:
    ///     `float3 name(float3 base, ShaderMaterialVertex in, constant ShaderMaterialParameters& params,
    ///     texture2d<float> detail, texture2d<float> map)`. `detail` is valid only where `params.vector4.z` is
    ///     above zero.
    package init(function: String, source: String) {
        self.function = function
        self.source = source
    }

    /// Shows a layer on a surface, or turns it off with `nil`.
    @MainActor static func set(_ content: Content?, on surface: ShaderMaterial) {
        surface.parameters.vector12 = content?.first ?? .zero
        surface.parameters.vector13 = content?.second ?? .zero
        guard let content, let picture = surface.textures.first else { return }

        let own = Array(surface.textures.prefix(slot))
        surface.textures = own + Array(repeating: picture, count: slot - own.count) + [content.map]
    }
}
