import Foundation
import SH1Assets
import SH1Rendering
import simd

/// The wood on the two long walls of the café, one strip each, with the light that the disc paints into its mirrored
/// boards. The trim and the furniture of the same palette follow below them, laid out as on the disc.
enum CafePanelling {
    private static let palette = TexturePalette("THRCF1", 2)
    private static let file = "Panelling.rgba"
    private static let width = 3584, height = 4096
    /// The planes of the walls in metres, and where their strips begin on the sheet, in pixels. No triangle of the
    /// palette crosses either of them.
    private static let strips: [Float: Float] = [-265: 0, -275: 1568]
    /// The upper corner of a wall in metres, and the pixels of a metre.
    private static let corner = SIMD2<Float>(0.8, 2.65), metre: Float = 560
    /// Where the rest begins on the page and on the sheet, and the pixels of a texel.
    private static let restTexel = SIMD2<Float>(0, 64), restTop = SIMD2<Float>(0, 3136), texel: Float = 10

    /// Nil without its picture.
    static func surface(in directory: URL) -> RoomDetail.Surface? {
        let file = directory.appending(path: file)
        guard LocalPicture.isComplete(file, width: width, height: height) else { return nil }

        return RoomDetail.Surface(
            palette, layer: .raw(file, width: width, height: height), mode: .replaceColor, coordinates: place)
    }

    private static func place(of corner: MapScene.Corner, atlas: Atlas) -> SIMD2<Float> {
        let point = corner.position, size = SIMD2(Float(width), Float(height))
        if let top = strips[point.z] {
            return (SIMD2(point.x - self.corner.x, self.corner.y - point.y) * metre + SIMD2(0, top)) / size
        }
        return ((atlas.texel(corner.uv, palette: palette.index) - restTexel) * texel + restTop) / size
    }
}
