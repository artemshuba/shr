import AtomicBase
import CoreImage
import Metal
import SH1Assets
import Foundation

/// Additional surface detail for the PAL café. The original TIM and UVs keep
/// their colour, baked illumination, contact shadows and cutout alpha.
struct CafeTextures {
    enum Surface: Hashable {
        case original, floor, panelling, uprightBoards, upholstery, counter, ceiling

        /// The palette selects a material island within the indexed TIM.
        static func identify(_ batch: MapScene.Batch, uv: SIMD2<Float>) -> Self {
            let atlas = batch.atlas
            guard atlas.width == 256, atlas.height == 256 else { return .original }
            let col = Int(uv.x * Float(atlas.atlasWidth)) / atlas.width
            let row = Int(uv.y * Float(atlas.atlasHeight)) / atlas.height
            switch (batch.texture, row * atlas.columns + col) {
            case ("THRCF1", 0): return .floor
            case ("THRCF1", 2): return .panelling
            case ("THRCF4", 3): return .uprightBoards
            case ("THRCF1", 3): return .ceiling
            case ("THRCF1", 5), ("THRCF4", 4): return .counter
            case ("THRCF4", 2): return .upholstery
            default: return .original
            }
        }

        /// How it returns the light of ``LightingMode/enhanced``.
        var finish: LitRoom.Finish {
            switch self {
            case .counter: LitRoom.Finish(roughness: 0.35, specular: 0.9)
            case .floor: LitRoom.Finish(roughness: 0.45, specular: 0.7)
            case .upholstery: LitRoom.Finish(roughness: 0.5, specular: 0.6)
            case .original, .panelling, .uprightBoards, .ceiling: .matte
            }
        }

        func coordinates(_ corner: MapScene.Corner, atlas: Atlas) -> Vector2 {
            let p = corner.position
            switch self {
            case .floor, .ceiling:
                // One 4 × 4 tile repeat spans two metres, across all floor triangles.
                return Vector2(p.x / 2, -p.z / 2)
            case .panelling:
                return Vector2((p.x - p.z) / 2, -p.y / 2)
            case .uprightBoards:
                return Vector2((p.y + 0.25 * (p.x + p.z)) / 2, (p.x - p.z) / 1.5)
            case .counter:
                return Vector2((p.x + p.y) / 1.5, (p.y - p.z) / 1.5)
            case .upholstery:
                // Follow the furnishing even when instances are rotated.
                return Vector2(
                    corner.uv.x * Float(atlas.atlasWidth) / 96,
                    corner.uv.y * Float(atlas.atlasHeight) / 96)
            case .original:
                return .zero
            }
        }
    }

    private let layers: [Surface: TextureReference]
    static let weight: Float = 3
    /// ``OpeningFog`` with the added detail.
    static let shaderID = "shr.map0_s01"

    static var shaders: SurfaceShaders {
        get throws {
            let source = try OpeningFog.shader("CafeDetail")
            return SurfaceShaders(detail: SurfaceDetail(function: "cafe_detail", source: source))
        }
    }

    @MainActor static func register(on renderer: MetalRenderer) throws {
        try OpeningFog.register(on: renderer, id: shaderID, shaders: shaders)
    }

    init?() {
        guard let url = Bundle.module.url(forResource: "CafeMaterials", withExtension: "png"),
            let sheet = CIImage(contentsOf: url), sheet.extent.width == sheet.extent.height
        else { return nil }
        let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
        let half = Int(sheet.extent.width) / 2

        // Normalize the four swatches into linear multipliers with headroom
        // for bright scuffs. Core Image measures its crop from the bottom left.
        func layer(_ col: Int, _ row: Int, midpoint: CGFloat, strength: CGFloat, chroma: CGFloat = 0)
            -> TextureReference
        {
            let border = col == 0 && row == 0 ? 1 : 4
            let side = half - 2 * border
            let bounds = CGRect(x: col * half + border, y: (1 - row) * half + border, width: side, height: side)
            let weight = CGFloat(Self.weight)
            let gain = 255 * strength / (midpoint * weight)
            let bias = (1 - strength) / weight
            let l = gain * (1 - chroma), c = gain * chroma
            let image = sheet.cropped(to: bounds).applyingFilter(
                "CIColorMatrix",
                parameters: [
                    "inputRVector": CIVector(x: 0.3 * l + c, y: 0.6 * l, z: 0.1 * l, w: 0),
                    "inputGVector": CIVector(x: 0.3 * l, y: 0.6 * l + c, z: 0.1 * l, w: 0),
                    "inputBVector": CIVector(x: 0.3 * l, y: 0.6 * l, z: 0.1 * l + c, w: 0),
                    "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0),
                ])
            var rgba = [UInt8](repeating: 0, count: side * side * 4)
            context.render(image, toBitmap: &rgba, rowBytes: side * 4, bounds: bounds, format: .RGBA8, colorSpace: nil)
            return .generated(TextureAsset(width: side, height: side, bytes: rgba), colorEncoding: .linear)
        }
        let laminate = layer(1, 1, midpoint: 130, strength: 1.55)
        let walnut = layer(1, 0, midpoint: 23, strength: 0.97, chroma: 0.06)
        layers = [
            .floor: layer(0, 0, midpoint: 51, strength: 1.35, chroma: 0.38),
            .panelling: walnut, .uprightBoards: walnut,
            .upholstery: layer(0, 1, midpoint: 80, strength: 1.55),
            .counter: laminate, .ceiling: laminate,
        ]
    }

    subscript(_ surface: Surface) -> TextureReference? { layers[surface] }

    /// Keep whole triangles together. Emit groups in order of first use so
    /// switching detail on and off never changes draw order.
    static func groups(_ corners: [MapScene.Corner], batch: MapScene.Batch) -> [(Surface, [MapScene.Corner])] {
        guard batch.texture == "THRCF1" || batch.texture == "THRCF4" else { return [(.original, corners)] }
        var groups: [(Surface, [MapScene.Corner])] = []
        for i in stride(from: 0, to: corners.count, by: 3) {
            let surface = Surface.identify(batch, uv: corners[i].uv)
            if let index = groups.firstIndex(where: { $0.0 == surface }) {
                groups[index].1.append(contentsOf: corners[i..<i + 3])
            } else {
                groups.append((surface, Array(corners[i..<i + 3])))
            }
        }
        return groups
    }
}
