import AtomicBase
import Metal
import SH1Assets

/// What a ``StreetMod`` can build on.
@MainActor package struct StreetScene {
    /// The fog color of the original, in display values.
    package nonisolated static var fogColor: SIMD3<Float> { OpeningFog.background }
    /// The direction of the light that casts the shadows, as a unit vector.
    package nonisolated static var towardSun: SIMD3<Float> { LitStreet.towardSky }

    package let map: MapScene
    /// The point of the disc's coordinates that is drawn at zero, in metres. Subtract it from every position.
    package let origin: SIMD3<Float>
    let renderer: MetalRenderer
    package var device: MTLDevice { renderer.device }

    /// A material that takes the lighting and fog of the street once it is listed in ``StreetAddition/materials``.
    /// - Parameters:
    ///   - original: The unlit look.
    ///   - image: The picture of `original`.
    package func material(_ original: TextureMaterial, image: TextureAsset) -> ShaderMaterial {
        OpeningFog.material(original, image: image, enabled: true)
    }
}
