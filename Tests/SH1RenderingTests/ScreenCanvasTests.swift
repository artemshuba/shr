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

    /// Many triangles at once look like one after the other, also where the threads meet.
    @Test func trianglesCoverEachOther() {
        let texture = ScreenCanvas.Texture(
            width: 2, height: 2, rgba: [255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 0, 0, 0, 0])
        let faces = (0..<40).map { index in
            [SIMD2<Float>(-90, -110), [80, -30], [-20, 115]].map { point in
                let turn = Float(index) * 7
                return ScreenCanvas.Corner(
                    point: [point.x + turn / 4, point.y - turn / 9],
                    texel: [abs(point.x + turn).truncatingRemainder(dividingBy: 2), index % 2 == 0 ? 0.3 : 1.6])
            }
        }
        var single = ScreenCanvas(columns: 192, rows: Self.rows, scale: [4, 4]), many = single
        for face in faces { single.triangle(face[0], face[1], face[2], texture: texture) }
        many.triangles(faces.map { ($0, 0) }, textures: [texture])
        #expect(single.pixels == many.pixels && !many.isBlack)
    }

    @Test func darkeningEndsAtBlack() {
        var canvas = ScreenCanvas(columns: 4, rows: 4, scale: [1, 1])
        canvas.fill([-2, -2], [2, 2], [200, 10, 0])
        canvas.darken(by: 20)
        #expect(canvas.pixels.allSatisfy { $0 == [180, 0, 0, 255] } && !canvas.isBlack)
        canvas.darken(by: 200)
        #expect(canvas.isBlack)
    }
}
