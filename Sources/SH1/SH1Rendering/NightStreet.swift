import AtomicBase
import Foundation
import Metal
import SH1Assets
import SH1Game
import SHCore
import SHRendering
import simd

/// Draws the street, its trees and the characters in the light of a dark map, WORLD_ENV_PRESETS[6] and [3].
///
/// The original lights the corners of a polygon and blends between them, and so do these shaders.
@MainActor
final class NightStreet {
    /// The flashlight on Harry's chest, in the renderer's axes.
    struct Lamp {
        let position, direction: SIMD3<Float>

        /// - Parameters:
        ///   - pose: Harry's joints.
        ///   - place: Where the pose stands on the street.
        init(pose: CharacterPose, at place: SIMD3<Float>, yaw: Float) {
            let lamp = MapLamp(pose: pose, at: place, yaw: yaw, environment: .on)
            self.init(position: lamp.position, direction: lamp.direction)
        }

        init(position: SIMD3<Float>, direction: SIMD3<Float>) {
            self.position = position
            self.direction = direction
        }
    }

    enum Surface: String, CaseIterable {
        case street = "shr.night.street"
        case crown = "shr.night.crown"
        case body = "shr.night.body"
        case translucentBody = "shr.night.translucent-body"
        /// Faces that add their texture to the picture behind them.
        case glow = "shr.night.glow"
        /// Faces that mix with the picture behind them, half of each. See ``VeiledBody``.
        case veil = "shr.night.veil"

        fileprivate var vertexFunction: String {
            switch self {
            case .street: "night_street_vertex"
            case .crown: "night_crown_vertex"
            case .body, .translucentBody, .glow, .veil: "night_body_vertex"
            }
        }

        fileprivate var fragmentFunction: String {
            switch self {
            case .street, .crown, .body: "night_surface"
            case .translucentBody: "night_translucent"
            case .glow: "night_glow"
            case .veil: "night_veil"
            }
        }
    }

    private struct Original {
        let material: ShaderMaterial
        let shaderID: String
        let parameters: ShaderMaterialParameters
    }

    /// The default of the brightness screen, 8 × 3 + 4. Preset 1 leaves the screen quad out, both night presets draw it.
    static let brightness: Float = 28

    private var originals: [Original] = []

    static func register(on renderer: MetalRenderer) throws {
        let header = try ShaderMaterialSourceSupport.shaderMaterialHeader()
        let knots = "constant uchar fogKnots[17] = {\(OpeningFog.knots.map(String.init).joined(separator: ","))};"
        let code = [knots, CombatPalette.kernel, CombatPalette.display, try OpeningFog.shader("NightStreet")]
        let source = try OpeningFog.source(header: header, code: code.joined(separator: "\n"))
        let library = try renderer.device.makeLibrary(source: source, options: nil)
        for surface in Surface.allCases {
            try renderer.registerShaderMaterial(
                MetalShaderMaterialDefinition(
                    shaderID: surface.rawValue, fragmentFunctionName: surface.fragmentFunction,
                    vertexFunctionName: surface.vertexFunction, library: library))
        }
        try renderer.registerShaderMaterial(
            MetalShaderMaterialDefinition(
                shaderID: LensFlareMesh.id, fragmentFunctionName: "night_flare", library: library))
    }

    /// A material for a character. ``light(_:_:lamp:fog:brightness:)`` lights it.
    /// - Parameter surface: One of a body.
    static func body(image: TextureAsset, as surface: Surface, opacityThreshold: Float) -> ShaderMaterial {
        let translucent = surface != .body
        return ShaderMaterial(
            shaderID: surface.rawValue,
            parameters: ShaderMaterialParameters([SIMD4(1, 0, 0, 0), SIMD4(0, 0, 0, opacityThreshold)]),
            textures: [.generated(image, colorEncoding: .linear)],
            fallbackSurface: SurfaceProperties(baseColor: .zero), fallbackLightingEnabled: false,
            rasterBlendMode: translucent ? .alphaBlend : .opaque, cullMode: translucent ? .back : .none)
    }

    /// Whether the material belongs to the night now.
    static func draws(_ material: ShaderMaterial) -> Bool { Surface(rawValue: material.shaderID) != nil }

    /// - Parameters:
    ///   - brightness: What the brightness screen adds to every pixel, 8 bits.
    ///   - haze: The 8-bit color of the fog.
    static func light(
        _ material: ShaderMaterial, _ light: LightEnvironment, lamp: Lamp, fog: Bool = true,
        brightness: Float = NightStreet.brightness, haze: SIMD3<Float> = .zero
    ) {
        let spot = Float(light.spot) / 4096
        // Each field with the precision the packets keep.
        let tint = SIMD3<Float>(Float(light.tint.x >> 5), Float(light.tint.y >> 5), Float(light.tint.z >> 5)) / 128
        material.parameters.vector1 = SIMD4(tint, material.parameters.vector1.w)
        material.parameters.vector4 = SIMD4(lamp.position, spot)
        material.parameters.vector5 = SIMD4(lamp.direction, Float(light.levelLimit))
        material.parameters.vector6 = SIMD4(
            Float(light.world >> 5) / 128, Float(light.spot >> 8),
            light.hasFog && fog ? 4096 / Float(light.fogDistance) : 0, brightness)
        material.parameters.vector7 = SIMD4(haze, 0)
    }

    /// Takes a material of the street until ``restore()``.
    func take(_ material: ShaderMaterial, as surface: Surface) {
        originals.append(
            Original(material: material, shaderID: material.shaderID, parameters: material.parameters))
        material.shaderID = surface.rawValue
    }

    func restore() {
        for original in originals {
            original.material.shaderID = original.shaderID
            original.material.parameters = original.parameters
        }
        originals.removeAll()
    }

    func update(
        _ light: LightEnvironment, lamp: Lamp, fog: Bool, brightness: Float = NightStreet.brightness,
        haze: SIMD3<Float> = .zero
    ) {
        for original in originals {
            Self.light(original.material, light, lamp: lamp, fog: fog, brightness: brightness, haze: haze)
        }
    }
}
