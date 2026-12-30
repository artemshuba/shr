import AtomicBase
import CoreImage
import Foundation
import SH1Assets
import SH1Rendering
import SHRendering

/// Finer tiles, wood, leather and laminate for the café from one picture, which repeat over the colors of the disc.
struct CafePatterns {
    /// A square sheet of four patterns: tiles and walnut above, leather and laminate below.
    private static let sheetName = "CafeMaterials.png"
    /// Lets the bright scuffs of a pattern brighten the texture up to three times.
    static let strength: Float = 3

    let directory: URL

    /// Nil without the picture.
    var detail: RoomDetail? {
        let surfaces = surfaces
        return surfaces.isEmpty ? nil : RoomDetail(mod: HDTextures.id, strength: Self.strength, surfaces: surfaces)
    }

    private var surfaces: [RoomDetail.Surface] {
        guard let sheet = Sheet(directory.appending(path: Self.sheetName)) else { return [] }

        let laminate = sheet.layer(1, 1, midpoint: 130, contrast: 1.55)
        let walnut = sheet.layer(1, 0, midpoint: 23, contrast: 0.97, chroma: 0.06)
        let layers: [CafeSurface: DeferredTexture] = [
            .floor: sheet.layer(0, 0, midpoint: 51, contrast: 1.35, chroma: 0.38),
            .panelling: walnut, .uprightBoards: walnut,
            .upholstery: sheet.layer(0, 1, midpoint: 80, contrast: 1.55),
            .counter: laminate, .ceiling: laminate,
        ]
        return CafeSurface.allCases.flatMap { surface in
            layers[surface].map { layer in
                surface.palettes.map { RoomDetail.Surface($0, layer: layer, coordinates: surface.coordinates) }
            } ?? []
        }
    }

    /// Cuts the picture into patterns.
    private struct Sheet {
        private let file: URL
        private let width: Int

        init?(_ file: URL) {
            guard let size = LocalPicture.size(of: file), size.x == size.y else { return nil }

            self.file = file
            width = size.x
        }

        /// Turns one pattern into linear multipliers with headroom for bright scuffs.
        /// - Parameters:
        ///   - midpoint: The brightness from 0 to 255 that leaves the texture as it is.
        ///   - chroma: How much of its own color the pattern keeps, from 0 to 1.
        func layer(_ column: Int, _ row: Int, midpoint: CGFloat, contrast: CGFloat, chroma: CGFloat = 0)
            -> DeferredTexture
        {
            // The patterns bleed into each other. The tiles need their outer joints to repeat.
            let border = column == 0 && row == 0 ? 1 : 4
            let half = width / 2, side = half - 2 * border
            // Core Image measures from the bottom left.
            let bounds = CGRect(
                x: column * half + border, y: (1 - row) * half + border, width: side, height: side)

            let strength = CGFloat(CafePatterns.strength)
            let gain = 255 * contrast / (midpoint * strength), bias = (1 - contrast) / strength
            let gray = gain * (1 - chroma), own = gain * chroma
            let parameters = [
                "inputRVector": CIVector(x: 0.3 * gray + own, y: 0.6 * gray, z: 0.1 * gray, w: 0),
                "inputGVector": CIVector(x: 0.3 * gray, y: 0.6 * gray + own, z: 0.1 * gray, w: 0),
                "inputBVector": CIVector(x: 0.3 * gray, y: 0.6 * gray, z: 0.1 * gray + own, w: 0),
                "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0),
            ]
            let file = file
            return DeferredTexture {
                CIImage(contentsOf: file).map { image in
                    let pattern = image.cropped(to: bounds).applyingFilter("CIColorMatrix", parameters: parameters)
                    let pixels = LocalPicture.pixels(of: pattern, in: bounds)
                    return .generated(TextureAsset(width: side, height: side, bytes: pixels), colorEncoding: .linear)
                }
            }
        }
    }
}
