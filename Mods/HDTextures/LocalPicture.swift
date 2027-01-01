import AtomicBase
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

    /// The whole PNG. The renderer can drop its bytes and read them again.
    static func texture(_ file: URL) -> TextureAsset? {
        guard let image = CIImage(contentsOf: file) else { return nil }

        return texture(width: Int(image.extent.width), height: Int(image.extent.height)) {
            CIImage(contentsOf: file).map { pixels(of: $0, in: $0.extent) }
        }
    }

    /// A picture that the renderer can drop and make again.
    static func texture(
        width: Int, height: Int, pixels: @escaping @Sendable () -> [UInt8]?
    ) -> TextureAsset? {
        guard let bytes = pixels() else { return nil }

        let asset = TextureAsset(width: width, height: height, bytes: bytes)
        asset.makeReloadable(pixels)
        return asset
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

extension DeferredTexture {
    /// A whole PNG with its colors as they are. Nil without a picture of exactly this size.
    static func picture(_ file: URL, width: Int, height: Int) -> DeferredTexture? {
        guard PictureHeader.size(of: file) == SIMD2(width, height) else { return nil }

        return DeferredTexture { LocalPicture.texture(file).map { .generated($0, colorEncoding: .linear) } }
    }
}
