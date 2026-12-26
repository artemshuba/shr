import AtomicBase
import CoreImage
import Foundation
import SH1Assets
import SH1Rendering

/// Finer tiles, wood, leather and laminate for the Café 5to2, from a picture in the player's folder. Without the
/// picture, the café looks as on the disc.
struct CafeTextures: RoomMod {
    static let title = "Enhanced Textures"

    /// A square sheet of four patterns: tiles and walnut above, leather and laminate below.
    private static let sheetName = "CafeMaterials.png"
    /// Lets the bright scuffs of a pattern brighten the texture up to three times.
    private static let strength: Float = 3

    let switches = [ModSwitch(title, isShownFirst: true)]

    func detail(of location: Location, pictures directory: URL?) -> RoomDetail? {
        guard location == .cafe, let file = directory?.appending(path: Self.sheetName), let sheet = Sheet(file) else {
            return nil
        }

        let laminate = sheet.layer(1, 1, midpoint: 130, contrast: 1.55)
        let walnut = sheet.layer(1, 0, midpoint: 23, contrast: 0.97, chroma: 0.06)
        let layers: [CafeSurface: TextureReference] = [
            .floor: sheet.layer(0, 0, midpoint: 51, contrast: 1.35, chroma: 0.38),
            .panelling: walnut, .uprightBoards: walnut,
            .upholstery: sheet.layer(0, 1, midpoint: 80, contrast: 1.55),
            .counter: laminate, .ceiling: laminate,
        ]
        let surfaces = CafeSurface.allCases.flatMap { surface in
            layers[surface].map { layer in
                surface.palettes.map { RoomDetail.Surface($0, layer: layer, coordinates: surface.coordinates) }
            } ?? []
        }

        return RoomDetail(title: Self.title, strength: Self.strength, surfaces: surfaces)
    }

    /// Cuts the picture into patterns.
    private struct Sheet {
        private let image: CIImage
        private let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])

        init?(_ file: URL) {
            guard let image = CIImage(contentsOf: file), image.extent.width == image.extent.height else { return nil }

            self.image = image
        }

        /// Turns one pattern into linear multipliers with headroom for bright scuffs.
        /// - Parameters:
        ///   - midpoint: The brightness from 0 to 255 that leaves the texture as it is.
        ///   - chroma: How much of its own color the pattern keeps, from 0 to 1.
        func layer(_ column: Int, _ row: Int, midpoint: CGFloat, contrast: CGFloat, chroma: CGFloat = 0)
            -> TextureReference
        {
            // The patterns bleed into each other. The tiles need their outer joints to repeat.
            let border = column == 0 && row == 0 ? 1 : 4
            let half = Int(image.extent.width) / 2, side = half - 2 * border
            // Core Image measures from the bottom left.
            let bounds = CGRect(
                x: column * half + border, y: (1 - row) * half + border, width: side, height: side)

            let strength = CGFloat(CafeTextures.strength)
            let gain = 255 * contrast / (midpoint * strength), bias = (1 - contrast) / strength
            let gray = gain * (1 - chroma), own = gain * chroma
            let pattern = image.cropped(to: bounds).applyingFilter(
                "CIColorMatrix",
                parameters: [
                    "inputRVector": CIVector(x: 0.3 * gray + own, y: 0.6 * gray, z: 0.1 * gray, w: 0),
                    "inputGVector": CIVector(x: 0.3 * gray, y: 0.6 * gray + own, z: 0.1 * gray, w: 0),
                    "inputBVector": CIVector(x: 0.3 * gray, y: 0.6 * gray, z: 0.1 * gray + own, w: 0),
                    "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0),
                ])
            var rgba = [UInt8](repeating: 0, count: side * side * 4)
            context.render(
                pattern, toBitmap: &rgba, rowBytes: side * 4, bounds: bounds, format: .RGBA8, colorSpace: nil)
            return .generated(TextureAsset(width: side, height: side, bytes: rgba), colorEncoding: .linear)
        }
    }
}
