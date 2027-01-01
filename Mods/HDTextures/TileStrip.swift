import AtomicBase
import CoreImage
import Foundation
import SH1Assets
import SH1Rendering
import simd

/// A rectangle of a page, such as the side of a curb, that one strip of a sheet replaces.
struct TileStrip: Decodable {
    /// Where the marks of the wear stand along the strip. Each kind has places of its own.
    struct Scatter: Decodable {
        let spacingMeters, chipChance, runoffChance: Float
        /// The middles of the variants on the sheet, from 0 to 1.
        let chipCenters, runoffCenters: SIMD4<Float>

        var isValid: Bool {
            let shares =
                [chipChance, runoffChance] + [chipCenters, runoffCenters].flatMap { [$0.x, $0.y, $0.z, $0.w] }
            return (0.25...10).contains(spacingMeters) && shares.allSatisfy { (0...1).contains($0) }
        }
    }

    private static let texels = 0..<256
    private static let leastSide = 16
    /// How much of the strip the rectangle covers. The rest keeps the filter off the next strip.
    private static let covered: Float = 0.99

    /// The first and the last texel on the page.
    let bounds: SIMD4<Int>
    /// The strip among those of the sheet, from above.
    let row, rows: Int
    /// The brightness beside that of the disc.
    let gain: Float
    /// How deep the chips are.
    let displacementScale: Float?
    let scatter: Scatter?

    var isValid: Bool {
        Self.texels.contains(bounds.x) && Self.texels.contains(bounds.y) && Self.texels.contains(bounds.z)
            && Self.texels.contains(bounds.w) && bounds.x < bounds.z && bounds.y < bounds.w
            && (1...32).contains(rows) && (0..<rows).contains(row) && (0.01...2).contains(gain)
            && (0...0.25).contains(displacementScale ?? 0)
    }

    /// The size of the strip in a sheet, or nil for a sheet that does not part into the rows.
    func size(in file: URL) -> SIMD2<Int>? {
        guard let size = LocalPicture.size(of: file), size.y.isMultiple(of: rows), size.y / rows >= Self.leastSide
        else {
            return nil
        }

        return [size.x, size.y / rows]
    }

    /// The strip in the brightness of the disc.
    func color(from file: URL) -> TextureAsset? {
        size(in: file).flatMap { size in
            LocalPicture.texture(width: size.x, height: size.y) { pixels(from: file, isColor: true) }
        }
    }

    /// The strip of the worn sheet, with the depth of its chips as the alpha. A layer of another mod needs the last
    /// slot of the material, so that both share one.
    func wear(from file: URL, depth: URL) -> TextureAsset? {
        guard let size = size(in: file), size == self.size(in: depth) else { return nil }

        return LocalPicture.texture(width: size.x, height: size.y) {
            guard var pixels = self.pixels(from: file, isColor: true),
                let depths = self.pixels(from: depth, isColor: false)
            else { return nil }

            for red in stride(from: 0, to: pixels.count, by: 4) { pixels[red + 3] = depths[red] }
            return pixels
        }
    }

    /// From the atlas with all palettes to the strip.
    func transform(palette: Int, atlas: Atlas) -> SIMD4<Float> {
        let corner = SIMD2(palette % atlas.columns * atlas.width, palette / atlas.columns * atlas.height)
        let first = SIMD2<Float>(corner &+ [bounds.x, bounds.y]) + 0.5
        let scale = Self.covered / SIMD2<Float>(Float(bounds.z - bounds.x), Float(bounds.w - bounds.y))
        let offset = (1 - Self.covered) / 2 - first * scale
        return [offset.x, offset.y, Float(atlas.atlasWidth) * scale.x, Float(atlas.atlasHeight) * scale.y]
    }

    private func pixels(from file: URL, isColor: Bool) -> [UInt8]? {
        guard let size = size(in: file), let sheet = CIImage(contentsOf: file) else { return nil }

        // Core Image counts from below.
        let bounds = CGRect(x: 0, y: (rows - 1 - row) * size.y, width: size.x, height: size.y)
        let image =
            isColor ? sheet.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: log2(gain)]) : sheet
        return LocalPicture.pixels(of: image, in: bounds)
    }
}
