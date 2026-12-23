import AppKit
import SHRendering

extension RenderStage {
    /// Renders the current scene without overlays and encodes it as PNG.
    func snapshot(size: CGSize = CGSize(width: 1280, height: 800)) async throws -> Data {
        guard let image = await renderImage(size: size),
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: image.width,
                pixelsHigh: image.height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: image.width * 4, bitsPerPixel: 32),
            let data = rep.bitmapData
        else { throw CocoaError(.fileWriteUnknown) }

        image.rgba8Pixels.withUnsafeBufferPointer { ptr in
            if let base = ptr.baseAddress { data.update(from: base, count: ptr.count) }
        }

        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
}
