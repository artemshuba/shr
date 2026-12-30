import Foundation
import ImageIO

/// What a file says about its picture before anything is unpacked, which takes long for a large PNG.
public enum PictureHeader {
    /// Width and height in pixels. Nil for a file that is missing or no picture.
    public static func size(of file: URL) -> SIMD2<Int>? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let values = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = values[kCGImagePropertyPixelWidth] as? Int,
            let height = values[kCGImagePropertyPixelHeight] as? Int
        else { return nil }

        return SIMD2(width, height)
    }
}
