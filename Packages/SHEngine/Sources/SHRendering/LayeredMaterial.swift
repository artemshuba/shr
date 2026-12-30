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
    /// The detail and, if there is one, the wear.
    public let textures: [DeferredTexture]
    /// Whether all four maps of the physically based material are there and fit each other.
    public let hasMaps: Bool
    public var hasWear: Bool { definition.wear != nil }

    /// The caller owns the source of the JSON. Image references are local filenames only.
    public init(json: Data, directory: URL) throws {
        let spec = try JSONDecoder().decode(Definition.self, from: json)
        guard !spec.sheet.isEmpty, !spec.sheet.contains("/"), spec.sheet.hasSuffix(".png"),
            spec.detailMeters > 0, (0...255).contains(spec.midpoint), spec.strength >= 0,
            (spec.protectedStrength ?? 0) >= 0, spec.wear?.valid != false
        else { throw LoadError.invalidDefinition }

        let count = spec.wear == nil ? 1 : 2, file = directory.appending(path: spec.sheet)
        guard let size = PictureHeader.size(of: file), (64...2048).contains(size.y), size.x == count * size.y
        else { throw LoadError.invalidSheet }

        self.directory = directory
        definition = spec
        hasMaps = spec.pbr?.valid == true && Self.isComplete(Self.maps(of: spec, in: directory))
        textures = (0..<count).map { column in
            DeferredTexture { Self.texture(of: file, column: column, size: size.y) }
        }
    }

    /// Atomic samples the original tint at UV1 and projects the baked maps in world space.
    /// The tint must be opaque. Only opt in if all four linear maps form a complete set.
    @MainActor public func physicalMaterial(tint: TextureReference, cullMode: MaterialCullMode) -> TextureMaterial? {
        guard hasMaps, let pbr = definition.pbr else { return nil }

        let maps = Self.maps(of: definition, in: directory)
        let scale = 1 / pbr.meters
        let depth = (pbr.grainMillimeters + pbr.crackMillimeters) / 1000
        let material = TextureMaterial(
            diffuse: .file(maps[0], colorEncoding: .linear),
            normal: .file(maps[1], colorEncoding: .linear),
            occlusionRoughnessMetallicTexture: .file(maps[2], colorEncoding: .linear),
            lightmapTexture: tint, lightLayerWeights: [4],
            displacementTexture: .file(maps[3], colorEncoding: .linear),
            uvTransform: MaterialUVTransform(scale: Vector2(scale, scale)),
            textureFactors: MaterialTextureFactors(displacementScale: depth),
            specularStrength: 0.32, cullMode: cullMode)
        material.textureMapping = .worldTriplanar
        return material
    }

    /// Bind after the base color at texture 18. LayeredSurface.metal uses slots 19–20
    /// and vectors 4–8. Leave the effect disabled until the host selects a mode. The slots hold the base color until
    /// then.
    /// - Parameter hasRepaint: Whether ``show(_:repaint:on:)`` gets one.
    @MainActor public func bind(to material: ShaderMaterial, hasRepaint: Bool = false) {
        let spec = definition
        let axis: Float =
            switch spec.projection {
            case .xz: 0
            case .xy: 1
            case .yz: 2
            }
        if let base = material.textures.first {
            material.textures = Array(repeating: base, count: 1 + (hasRepaint ? 2 : textures.count))
        }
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

    /// Shows a mode after ``bind(to:hasRepaint:)``, or the original if a picture cannot be read any more.
    /// - Parameter repaint: Takes the place of the wear in ``Mode/upscaled``.
    @MainActor public func show(_ mode: Mode, repaint: DeferredTexture? = nil, on material: ShaderMaterial) {
        guard mode != .original else {
            material.parameters.vector4.x = 0
            return
        }

        var layers = textures
        if mode == .upscaled, let repaint { layers = [textures[0], repaint] }
        let references = layers.compactMap(\.reference), isComplete = references.count == layers.count
        if isComplete { material.textures.replaceSubrange(1...references.count, with: references) }
        material.parameters.vector4.x = Float(isComplete ? mode.rawValue : 0)
    }

    /// Concatenate after Atomic's public shader header and before the host's fragment.
    public static func shaderSource() throws -> String {
        guard
            let url = Bundle.module.url(forResource: "LayeredSurface", withExtension: "metal", subdirectory: "Shaders")
        else { throw LoadError.missingShader }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Color, normals, ORM and height.
    private static func maps(of definition: Definition, in directory: URL) -> [URL] {
        let stem = definition.sheet.dropLast(4)
        return ["Color", "Normal", "ORM", "Height"].map { directory.appending(path: "\(stem)-\($0).png") }
    }

    /// Whether the maps are squares of one size.
    private static func isComplete(_ maps: [URL]) -> Bool {
        let sizes = maps.map(PictureHeader.size)
        guard let first = sizes.first ?? nil else { return false }

        return (64...4096).contains(first.x) && first.x == first.y && sizes.allSatisfy { $0 == first }
    }

    /// One square of the sheet, without the pixels along its edges, where scans meet.
    private static func texture(of file: URL, column: Int, size: Int) -> TextureReference? {
        guard let sheet = CIImage(contentsOf: file) else { return nil }

        let edge = 2, side = size - 2 * edge
        let bounds = CGRect(x: column * size + edge, y: edge, width: side, height: side)
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false]).render(
            sheet, toBitmap: &bytes, rowBytes: side * 4, bounds: bounds, format: .RGBA8, colorSpace: nil)
        return .generated(TextureAsset(width: side, height: side, bytes: bytes), colorEncoding: .linear)
    }
}
