import CoreGraphics
import Foundation
import SH1Assets

/// Decodes the pictures of a movie in the background, roughly in their order.
enum MoviePictures {
    struct Picture: Sendable {
        let index: Int
        let image: CGImage
    }

    /// Pictures that are decoded at the same time.
    private static let width = 3

    /// Stops when nobody reads the stream any more.
    static func decode(_ media: StoryMedia) -> AsyncThrowingStream<Picture, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .utility) {
                do {
                    try await withThrowingTaskGroup(of: Picture.self) { group in
                        for index in media.frames.indices {
                            if index >= width, let picture = try await group.next() { continuation.yield(picture) }
                            try Task.checkCancellation()
                            group.addTask { Picture(index: index, image: try image(of: media.frames[index])) }
                        }
                        for try await picture in group { continuation.yield(picture) }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func image(of frame: Data) throws -> CGImage {
        let rgba = try MDEC.decode(frame)
        guard let provider = CGDataProvider(data: rgba as CFData),
            let image = CGImage(
                width: MDEC.width, height: MDEC.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: MDEC.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw CocoaError(.fileReadCorruptFile) }

        return image
    }
}
