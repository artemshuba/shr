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
        /// HarryBone_Root and HarryBone_Torso.
        private static let root = 0, torso = 1
        /// In the torso's space, in 1/256 m with Y down.
        private static let offset = SIMD4<Float>(-0.08 * 256, -0.28 * 256, 0.12 * 256, 1)
        /// 15 degrees down in the root's space.
        private static let beam = SIMD4<Float>(0, sin(.pi / 12), cos(.pi / 12), 0)

        let position, direction: SIMD3<Float>

        /// - Parameters:
        ///   - pose: Harry's joints.
        ///   - place: Where the pose stands on the street.
        init(pose: CharacterPose, at place: SIMD3<Float>, yaw: Float) {
            let turn = simd_quatf(angle: -yaw, axis: [0, 1, 0])
            let point = pose.joints[Self.torso] * Self.offset, way = pose.joints[Self.root] * Self.beam
            position = place + turn.act([point.x, point.y, point.z])
            direction = simd_normalize(turn.act([way.x, way.y, way.z]))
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

        fileprivate var vertexFunction: String {
            switch self {
            case .street: "night_street_vertex"
            case .crown: "night_crown_vertex"
            case .body, .translucentBody: "night_body_vertex"
            }
        }

        fileprivate var fragmentFunction: String {
            self == .translucentBody ? "night_translucent" : "night_surface"
        }
    }

    private struct Original {
        let material: ShaderMaterial
        let shaderID: String
        let parameters: ShaderMaterialParameters
    }

    /// The default of the brightness screen. Preset 1 leaves the screen quad out, both night presets draw it.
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
    static func body(image: TextureAsset, translucent: Bool, opacityThreshold: Float) -> ShaderMaterial {
        ShaderMaterial(
            shaderID: (translucent ? Surface.translucentBody : .body).rawValue,
            parameters: ShaderMaterialParameters([SIMD4(1, 0, 0, 0), SIMD4(0, 0, 0, opacityThreshold)]),
            textures: [.generated(image, colorEncoding: .linear)],
            fallbackSurface: SurfaceProperties(baseColor: .zero), fallbackLightingEnabled: false,
            rasterBlendMode: translucent ? .alphaBlend : .opaque, cullMode: translucent ? .back : .none)
    }

    /// Whether the material belongs to the night now.
    static func draws(_ material: ShaderMaterial) -> Bool { Surface(rawValue: material.shaderID) != nil }

    static func light(
        _ material: ShaderMaterial, _ light: LightEnvironment, lamp: Lamp, fog: Bool = true,
        brightness: Float = NightStreet.brightness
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

    func update(_ light: LightEnvironment, lamp: Lamp, fog: Bool) {
        for original in originals { Self.light(original.material, light, lamp: lamp, fog: fog) }
    }
}
