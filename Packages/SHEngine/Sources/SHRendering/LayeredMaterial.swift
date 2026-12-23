import AtomicBase
import CoreImage
import Foundation

/// A world-space detail layer over an existing color, optionally paired with a wear map.
/// A sheet contains one square per layer, left to right. Values are linear grayscale.
public struct LayeredMaterial {
    public enum Mode: Int, Hashable, Sendable {
        case original = 0, upscaled = 1, layered = 2
    }

    private enum Projection: String, Decodable {
        case xz, xy, yz
    }

    private struct PBR: Decodable {
        let meters, grainMillimeters, crackMillimeters: Float

        var valid: Bool {
            (0.01...100).contains(meters) && (0...50).contains(grainMillimeters)
                && (0...100).contains(crackMillimeters)
        }
    }

    private struct Wear: Decodable {
        let meters, strength, fractureStrength, desaturation: Float
        let detailStrength, reliefStrength, moistureMeters, darkening, sheen: Float

        var valid: Bool {
            meters > 0 && moistureMeters > 0 && strength >= 0 && detailStrength >= 0 && reliefStrength >= 0
                && [fractureStrength, desaturation, darkening, sheen].allSatisfy { (0...1).contains($0) }
        }
    }

    private struct Definition: Decodable {
        let sheet: String
        let projection: Projection
        let detailMeters, midpoint, strength: Float
        let protectedStrength: Float?
        let wear: Wear?
        let pbr: PBR?
    }

    public enum LoadError: Error, Equatable {
        case invalidDefinition, invalidSheet, missingShader
    }

    private let definition: Definition
    private let directory: URL
    private let textures: [TextureReference]
    public var hasWear: Bool { definition.wear != nil }
    public var wearTexture: TextureReference? { hasWear ? textures.last : nil }

    /// The caller owns the source of the JSON. Image references are local filenames only.
    public init(json: Data, directory: URL) throws {
        let spec = try JSONDecoder().decode(Definition.self, from: json)
        guard !spec.sheet.isEmpty, !spec.sheet.contains("/"), spec.sheet.hasSuffix(".png"),
            spec.detailMeters > 0, (0...255).contains(spec.midpoint), spec.strength >= 0,
            (spec.protectedStrength ?? 0) >= 0, spec.wear?.valid != false
        else { throw LoadError.invalidDefinition }

        let count = spec.wear == nil ? 1 : 2
        guard let sheet = CIImage(contentsOf: directory.appending(path: spec.sheet)),
            (64...2048).contains(sheet.extent.height), sheet.extent.width == CGFloat(count) * sheet.extent.height
        else { throw LoadError.invalidSheet }

        self.directory = directory
        definition = spec
        let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
        // Exclude the two pixels along each edge where scans meet.
        let size = Int(sheet.extent.height)
        let side = size - 4
        textures = (0..<count).map { column in
            let bounds = CGRect(x: column * size + 2, y: 2, width: side, height: side)
            var bytes = [UInt8](repeating: 0, count: side * side * 4)
            context.render(sheet, toBitmap: &bytes, rowBytes: side * 4, bounds: bounds, format: .RGBA8, colorSpace: nil)
            return .generated(TextureAsset(width: side, height: side, bytes: bytes), colorEncoding: .linear)
        }
    }

    /// Atomic samples the original tint at UV1 and projects the baked maps in world space.
    /// The tint must be opaque. Only opt in if all four linear maps form a complete set.
    @MainActor public func physicalMaterial(tint: TextureReference, cullMode: MaterialCullMode) -> TextureMaterial? {
        guard let pbr = definition.pbr, pbr.valid else { return nil }
        let stem = String(definition.sheet.dropLast(4))
        func map(_ name: String) -> URL { directory.appending(path: "\(stem)-\(name).png") }
        var side: CGFloat?
        for name in ["Color", "Normal", "ORM", "Height"] {
            guard let image = CIImage(contentsOf: map(name)), (64...4096).contains(image.extent.width),
                image.extent.width == image.extent.height, side == nil || side == image.extent.width
            else { return nil }
            side = image.extent.width
        }

        let scale = 1 / pbr.meters
        let depth = (pbr.grainMillimeters + pbr.crackMillimeters) / 1000
        let material = TextureMaterial(
            diffuse: .file(map("Color"), colorEncoding: .linear),
            normal: .file(map("Normal"), colorEncoding: .linear),
            occlusionRoughnessMetallicTexture: .file(map("ORM"), colorEncoding: .linear),
            lightmapTexture: tint, lightLayerWeights: [4],
            displacementTexture: .file(map("Height"), colorEncoding: .linear),
            uvTransform: MaterialUVTransform(scale: Vector2(scale, scale)),
            textureFactors: MaterialTextureFactors(displacementScale: depth),
            specularStrength: 0.32, cullMode: cullMode)
        material.textureMapping = .worldTriplanar
        return material
    }

    /// Bind after the base color at texture 18. LayeredSurface.metal uses slots 19–20
    /// and vectors 4–8. Leave the effect disabled until the host selects a mode.
    @MainActor public func bind(to material: ShaderMaterial) {
        let spec = definition
        let axis: Float =
            switch spec.projection {
            case .xz: 0
            case .xy: 1
            case .yz: 2
            }
        material.textures = Array(material.textures.prefix(1)) + textures
        material.parameters.vector4 = [0, axis, spec.detailMeters, spec.midpoint / 255]
        material.parameters.vector5 = [spec.strength, spec.protectedStrength ?? spec.strength, 0, 0]
        if let wear = spec.wear {
            material.parameters.vector6 = [wear.meters, wear.strength, wear.fractureStrength, wear.desaturation]
            material.parameters.vector7 = [
                wear.detailStrength, wear.reliefStrength, wear.moistureMeters, wear.darkening,
            ]
            material.parameters.vector8 = [wear.sheen, 0, 0, 0]
        } else {
            material.parameters.vector6 = .zero
            material.parameters.vector7 = .zero
            material.parameters.vector8 = .zero
        }
    }

    @MainActor public static func setMode(_ mode: Mode, on material: ShaderMaterial) {
        material.parameters.vector4.x = Float(mode.rawValue)
    }

    /// Concatenate after Atomic's public shader header and before the host's fragment.
    public static func shaderSource() throws -> String {
        guard
            let url = Bundle.module.url(forResource: "LayeredSurface", withExtension: "metal", subdirectory: "Shaders")
        else { throw LoadError.missingShader }
        return try String(contentsOf: url, encoding: .utf8)
    }
}
