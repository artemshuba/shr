import Testing
@testable import SH1Rendering

struct ScreenCanvasTests {
    private static let rows = 240, blue = SIMD3<Float>(0, 0, 128)

    /// The frames of a scene begin outside of the picture.
    @Test(arguments: [SIMD2(1, 1), SIMD2(4, 2)]) func linesLeaveThePicture(_ scale: SIMD2<Int>) {
        var canvas = ScreenCanvas(rows: Self.rows, scale: scale)
        for place in [-200, 200] {
            canvas.line(from: [place, -300], to: [place, 300], Self.blue, Self.blue)
            canvas.line(from: [-300, place], to: [300, place], Self.blue, Self.blue)
        }
        #expect(canvas.pixels.allSatisfy { $0.z == 0 })

        canvas.line(from: [-300, 0], to: [300, 0], Self.blue, Self.blue)
        #expect(canvas.pixels.count { $0.z > 0 } == canvas.width * scale.y)
    }
}
