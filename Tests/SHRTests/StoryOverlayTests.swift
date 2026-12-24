import SwiftUI
import Testing
@testable import SHR

/// The topmost and the lowest row with something bright in it, in points.
@MainActor private func textRows(framed: Bool, bars: Double) throws -> ClosedRange<Int> {
    let size = CGSize(width: 640, height: 480)
    let overlay = StoryOverlay(
        subtitle: "Jesus!\nWhat is that?", image: nil, choice: nil, borderOpacity: bars, isFramed: framed)
    let image = try #require(ImageRenderer(content: overlay.frame(width: size.width, height: size.height)).cgImage)
    let width = image.width, height = image.height
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let context = try #require(
        CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    let rows = (0..<height).filter { row in
        (0..<width).contains { pixels[(row * width + $0) * 4] > 200 }
    }
    return try #require(rows.first)...(try #require(rows.last))
}

@MainActor @Test func remarksNeedNoBars() throws {
    let open = try textRows(framed: false, bars: 0)
    #expect(open.lowerBound > 380 && open.upperBound < 478)

    let framed = try textRows(framed: true, bars: 1)
    #expect(framed.upperBound < 480 - 46)
    #expect(framed.upperBound < open.upperBound)
}
