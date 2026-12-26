import SHCore
import SH1Assets
import simd
import Testing
@testable import SH1Game

/// VC_WARP_CAM_F and VC_WARP_WATCH_F, one without the other.
struct CameraCutTests {
    private static let first = (eye: SIMD3<Float>(0, 2, 0), target: SIMD3<Float>(0, 2, -4))
    private static let second = (eye: SIMD3<Float>(6, 3, 0), target: SIMD3<Float>(10, 3, 0))
    private static let step: Float = 1 / 120

    @Test func eyeAndViewCutAlone() {
        let start = Self.camera().pose, whole = Self.camera(cutting: .all).pose
        let eye = Self.camera(cutting: .eye).pose, view = Self.camera(cutting: .view).pose,
            none = Self.camera(cutting: []).pose

        #expect(eye.position == whole.position && view.position != whole.position && none.position != whole.position)
        #expect(
            simd_distance(view.position, start.position) < 0.1 && simd_distance(none.position, start.position) < 0.1)
        #expect(abs(eye.yaw - whole.yaw) > 0.5 && abs(none.yaw - start.yaw) < 0.1)
    }

    /// The fixed shot of a staircase asks for its cut in every picture.
    @Test func aCutToTheSamePlaceIsNone() {
        var camera = Self.camera()
        #expect(!Self.show(Self.first, cuts: .all, by: &camera))
        #expect(Self.show(Self.second, cuts: .all, by: &camera))
        #expect(!Self.show(Self.second, cuts: .all, by: &camera))
    }

    /// The camera at the first shot, or one step behind the change to the second one.
    private static func camera(cutting cuts: CameraCut? = nil) -> RoadCamera {
        var camera = RoadCamera(zones: [])
        show(first, cuts: .all, by: &camera)
        if let cuts { show(second, cuts: cuts, by: &camera) }
        return camera
    }

    @discardableResult
    private static func show(
        _ shot: (eye: SIMD3<Float>, target: SIMD3<Float>), cuts: CameraCut, by camera: inout RoadCamera
    ) -> Bool {
        camera.apply(.slowShot(eye: shot.eye, target: shot.target, cuts: cuts, limits: CameraLimits()))
        return camera.update(
            CameraSubject(position: .zero, yaw: 0, speed: 0, turnRate: 0, heading: 0), seconds: step)
    }
}
