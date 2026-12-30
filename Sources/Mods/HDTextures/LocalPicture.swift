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

        let asset = TextureAsset(
            width: Int(image.extent.width), height: Int(image.extent.height),
            bytes: pixels(of: image, in: image.extent))
        asset.makeReloadable { CIImage(contentsOf: file).map { pixels(of: $0, in: $0.extent) } }
        return asset
    }

    /// Whether a file holds as many pixels as its index says, four bytes each.
    static func isComplete(_ file: URL, width: Int, height: Int) -> Bool {
        let values = try? file.resourceValues(forKeys: [.fileSizeKey])
        return values?.fileSize == 4 * width * height
    }

    /// A file of nothing but pixels.
    static func rawTexture(_ file: URL, width: Int, height: Int) -> TextureAsset? {
        guard let data = try? Data(contentsOf: file), data.count == 4 * width * height else { return nil }

        let asset = TextureAsset(width: width, height: height, bytes: Array(data))
        asset.makeReloadable { (try? Data(contentsOf: file)).map(Array.init) }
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
    /// A file of nothing but pixels. See ``LocalPicture/isComplete(_:width:height:)``.
    static func raw(_ file: URL, width: Int, height: Int) -> DeferredTexture {
        DeferredTexture {
            LocalPicture.rawTexture(file, width: width, height: height).map { .generated($0, colorEncoding: .linear) }
        }
    }
}
