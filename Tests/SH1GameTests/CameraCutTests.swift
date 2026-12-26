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
        let start = Self.camera().pose, whole = Self.camera(cutting: (true, true)).pose
        let eye = Self.camera(cutting: (true, false)).pose, view = Self.camera(cutting: (false, true)).pose,
            none = Self.camera(cutting: (false, false)).pose

        #expect(eye.position == whole.position && view.position != whole.position && none.position != whole.position)
        #expect(
            simd_distance(view.position, start.position) < 0.1 && simd_distance(none.position, start.position) < 0.1)
        #expect(abs(eye.yaw - whole.yaw) > 0.5 && abs(none.yaw - start.yaw) < 0.1)
    }

    /// The fixed shot of a staircase asks for its cut in every picture.
    @Test func aCutToTheSamePlaceIsNone() {
        var camera = Self.camera()
        #expect(!Self.show(Self.first, cuts: (true, true), by: &camera))
        #expect(Self.show(Self.second, cuts: (true, true), by: &camera))
        #expect(!Self.show(Self.second, cuts: (true, true), by: &camera))
    }

    /// vcUserCamTarget takes back the cut of a release in the same picture, and vcUserWatchTarget does not.
    @Test func onlyANewEyeTakesBackACut() {
        var shot = SceneShot(cutsEye: true, cutsTarget: true)
        let takesEye = shot.take(.eye(Self.first.eye, limits: CameraLimits().move, cuts: false))
        let takesTarget = shot.take(.target(Self.first.target, limits: CameraLimits().turn, cuts: false))
        #expect(takesEye && takesTarget && !shot.cutsEye && shot.cutsTarget)
    }

    /// The camera at the first shot, or one step behind the change to the second one.
    private static func camera(cutting cuts: (eye: Bool, view: Bool)? = nil) -> RoadCamera {
        var camera = RoadCamera(zones: [])
        show(first, cuts: (true, true), by: &camera)
        if let cuts { show(second, cuts: cuts, by: &camera) }
        return camera
    }

    @discardableResult
    private static func show(
        _ shot: (eye: SIMD3<Float>, target: SIMD3<Float>), cuts: (eye: Bool, view: Bool),
        by camera: inout RoadCamera
    ) -> Bool {
        camera.apply(
            .part(SceneShot(eye: shot.eye, target: shot.target, cutsEye: cuts.eye, cutsTarget: cuts.view)))
        return camera.update(
            CameraSubject(position: .zero, yaw: 0, speed: 0, turnRate: 0, heading: 0), seconds: step)
    }
}
