import CoreImage
import Foundation
import SHRendering

/// Reads the player's pictures as they are, without a change of color.
enum LocalPicture {
    /// How long the side of a picture can be, in pixels.
    private static let sides = 16...4096
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])

    /// The size of a PNG in pixels, from its header alone. Nil for one that is missing, too small or too large.
    static func size(of file: URL) -> SIMD2<Int>? {
        guard let size = PictureHeader.size(of: file) else { return nil }

        return sides.contains(size.x) && sides.contains(size.y) ? size : nil
    }

    /// The upper row comes first, although `bounds` count from the lower left corner.
    static func pixels(of image: CIImage, in bounds: CGRect) -> [UInt8] {
        let width = Int(bounds.width), height = Int(bounds.height)
        var pixels = [UInt8](repeating: 0, count: 4 * width * height)
        context.render(
            image, toBitmap: &pixels, rowBytes: 4 * width, bounds: bounds, format: .RGBA8, colorSpace: nil)
        return pixels
    }
}
