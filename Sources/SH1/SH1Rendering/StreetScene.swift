import AtomicBase
import Foundation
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
    /// Optional local artwork supplied by the app.
    package var pictures: URL?
    package var device: MTLDevice { renderer.device }

    /// The source of a mod's own shader: Atomic's header, the functions of the street's shader, then `code`.
    ///
    /// `opening_fog` returns the original fog between 0 and 1, and `opening_linear` turns a mix of two colors of the
    /// original into linear light. Both suit a ``material(shader:)``, whose `vector0` holds the fog color in `xyz`.
    /// In the dark, `opening_linear` also needs the lift of the picture from `vector3.y` as its third argument.
    package static func shaderSource(_ code: String) throws -> String {
        try OpeningFog.source(header: ShaderMaterialSourceSupport.shaderMaterialHeader(), code: code)
    }

    /// A material that takes the lighting and fog of the street once it is listed in ``StreetAddition/materials``.
    /// - Parameters:
    ///   - original: The unlit look.
    ///   - image: The picture of `original`.
    package func material(_ original: TextureMaterial, image: TextureAsset) -> ShaderMaterial {
        OpeningFog.material(original, image: image, enabled: true)
    }

    /// A transparent, unlit material with a shader of the mod. It takes the fog of the street once it is listed in
    /// ``StreetAddition/fogMaterials``. The fog owns `vector0` and `vector3`.
    /// - Parameter id: From ``StreetMod/registerShaders(on:)``.
    package func material(shader id: String) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: id, parameters: ShaderMaterialParameters([SIMD4(OpeningFog.color, 1)]),
            fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .none)
    }
}
