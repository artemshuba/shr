/// The Metal function with which a mod draws the looks of its ``StreetSurface``s, inside the shader of the street.
/// It runs before the ``SurfaceLayer``, shadows and fog. The street has room for one.
package struct SurfaceDetail: Sendable {
    let function, source: String

    /// - Parameters:
    ///   - function: The name of the function in `source` that returns the new display color: `float3 name(float3 base,
    ///     ShaderMaterialVertex in, float3 eye, constant ShaderMaterialParameters& params, texture2d<float> atlas,
    ///     texture2d<float> detail, texture2d<float> wear)`. It runs for every surface of the street and has to return
    ///     `base` where the look is the original one. The vectors 4 to 11 and 14 belong to it. `vector4.z` is above
    ///     zero only while `detail` is bound, because a layer relies on that. The textures are the slots 1 and 2.
    package init(function: String, source: String) {
        self.function = function
        self.source = source
    }
}
