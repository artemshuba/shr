import SHCore
import simd
import Testing

@Suite struct CameraViewTests {
    struct Example: Sendable {
        let yaw, pitch: Float
        let right, up: SIMD3<Float>
    }

    /// Yaw 0 looks along −Z and turns towards +X. A positive pitch looks down.
    @Test(arguments: [
        Example(yaw: 0, pitch: 0, right: [1, 0, 0], up: [0, 1, 0]),
        Example(yaw: .pi / 2, pitch: 0, right: [0, 0, 1], up: [0, 1, 0]),
        Example(yaw: 0, pitch: .pi / 2, right: [1, 0, 0], up: [0, 0, -1])
    ])
    func axes(_ example: Example) {
        let view = CameraView(CameraPose(position: .zero, yaw: example.yaw, pitch: example.pitch))
        #expect(simd_distance(view.right, example.right) < 1e-6)
        #expect(simd_distance(view.up, example.up) < 1e-6)
    }

    /// `RenderStage` aims the camera along this direction.
    @Test func looksAlongThePose() {
        let yaw: Float = 0.7, pitch: Float = -0.3
        let view = CameraView(CameraPose(position: [5, 2, -9], yaw: yaw, pitch: pitch), origin: [4, 0, -10])
        #expect(view.eye == [1, 2, 1])

        let direction = SIMD3<Float>(sin(yaw) * cos(pitch), -sin(pitch), -cos(yaw) * cos(pitch))
        #expect(simd_distance(view.forward, direction) < 1e-6)
    }
}
