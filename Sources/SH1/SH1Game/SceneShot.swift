import SH1Assets
import simd

/// What a scene has told the camera. The road goes on with the part that the scene has not chosen.
struct SceneShot: Equatable, Sendable {
    /// Where the camera is: VC_USER_CAM_F.
    var eye: SIMD3<Float>?
    /// What the camera looks at: VC_USER_WATCH_F.
    var target: SIMD3<Float>?
    var limits = CameraLimits()
    /// VC_WARP_CAM_F and VC_WARP_WATCH_F. Whether the next picture has the eye or the view there at once.
    var cutsEye = false, cutsTarget = false
    var cuts: Bool { cutsEye || cutsTarget }
    /// Whether the road has both parts for itself.
    var isEmpty: Bool { eye == nil && target == nil }

    /// The same shot once a picture has shown it.
    var settled: Self {
        var result = self
        result.cutsEye = false
        result.cutsTarget = false
        return result
    }

    /// vcUserCamTarget and vcUserWatchTarget. A new eye takes back a cut of the same picture, but a new target does not.
    ///
    /// - Returns: Whether the request has something for the shot.
    mutating func take(_ request: ProgramRequest) -> Bool {
        switch request {
        case .eye(let place, let limits, let cut):
            eye = place
            self.limits.move = limits
            cutsEye = cut
        case .target(let place, let limits, let cut):
            target = place
            self.limits.turn = limits
            cutsTarget = cutsTarget || cut
        default: return false
        }

        return true
    }
}
