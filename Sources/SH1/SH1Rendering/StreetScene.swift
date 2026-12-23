import AtomicBase
import SH1Assets

/// What a ``StreetMod`` can build on.
@MainActor package struct StreetScene {
    package let map: MapScene
    /// The point of the disc's coordinates that is drawn at zero, in metres. Subtract it from every position.
    package let origin: SIMD3<Float>

    /// A material that takes the lighting and fog of the street once it is listed in ``StreetAddition/materials``.
    /// - Parameters:
    ///   - original: The unlit look.
    ///   - image: The picture of `original`.
    package func material(_ original: TextureMaterial, image: TextureAsset) -> ShaderMaterial {
        OpeningFog.material(original, image: image, enabled: true)
    }
}
