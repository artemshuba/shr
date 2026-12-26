import AtomicBase
import CoreGraphics
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// The light and the darkness that functions of the amusement park lay over the picture.
@MainActor
struct ScreenShapeMeshTests {
    /// What the brightness screen has added to the picture below, of 255.
    private static let added = 26

    /// The chip takes the blue shade of the rescue out before the brightness screen, and the darkness of the Flauros
    /// after it.
    @Test(.needsMetal) func onlyTheLastShapeTakesOutTheBrightness() async throws {
        let screen = try Screen(background: 0.3, brightness: Float(Self.added) / 255)
        let plain = try await screen.pixel(under: [])
        #expect(try await screen.pixel(under: [Self.shape(40, subtracts: true)]) == plain &- Self.seen(40))

        let first = try await screen.pixel(under: [Self.shape(255, subtracts: true)])
        let last = try await screen.pixel(under: [Self.shape(255, subtracts: true, isLast: true)])
        #expect(abs(first.x - Self.added) <= 1 && last == .zero, "\(first) \(last)")
    }

    /// One shape after another changes what is there already.
    @Test(.needsMetal) func shapesFollowEachOther() async throws {
        let screen = try Screen(background: 0.3, brightness: 0), plain = try await screen.pixel(under: [])
        let glow = Self.shape(50, subtracts: false), shade = Self.shape(255, subtracts: true, isLast: true)
        #expect(try await screen.pixel(under: [glow]) == plain &+ Self.seen(50))
        #expect(try await screen.pixel(under: [glow, glow]) == plain &+ 2 &* Self.seen(50))
        #expect(try await screen.pixel(under: [shade, glow]) == Self.seen(50))
        #expect(try await screen.pixel(under: [glow, shade]) == .zero)
    }

    /// What is left of a level after the dither and the five bits of a channel, on average.
    private static func seen(_ level: Int) -> SIMD3<Int> { SIMD3(repeating: (level - 4) * 255 / 248) }

    /// A gray shape over the whole screen.
    private static func shape(_ level: Int, subtracts: Bool, isLast: Bool = false) -> ScreenShape {
        let corners: [SIMD2<Int>] = [[-200, -150], [200, -150], [-200, 150], [200, 150]]
        return ScreenShape(
            corners: corners.map { ScreenShape.Corner(point: $0, color: SIMD3(repeating: level)) },
            subtracts: subtracts, depth: 0, isLast: isLast)
    }
}

@MainActor private struct Screen {
    private static let fov: Float = 50, side = 32
    private static let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)

    private let output: RenderStage
    private let mesh: ScreenShapeMesh
    private let brightness: Float

    init(background: Float, brightness: Float) throws {
        output = try RenderStage { _ in }
        try StormMesh.register(on: try #require(output.runtime.renderer as? MetalRenderer))
        mesh = ScreenShapeMesh(parent: output.scene.root)
        output.scene.environment.background = .color(Vector3(background, background, background))
        self.brightness = brightness
    }

    /// The color in the middle of the picture, 0 to 255.
    func pixel(under shapes: [ScreenShape]) async throws -> SIMD3<Int> {
        mesh.update(shapes, view: CameraView(Self.camera), fov: Self.fov, brightness: brightness)
        output.present(camera: Self.camera, origin: .zero, fov: Self.fov)

        let size = CGSize(width: Self.side, height: Self.side)
        let bytes = try #require(await output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
        let start = (Self.side / 2 * Self.side + Self.side / 2) * 4
        return [Int(bytes[start]), Int(bytes[start + 1]), Int(bytes[start + 2])]
    }
}
