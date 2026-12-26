import SH1Assets
import simd

/// What a script tells the camera. It holds until the next command.
enum CameraCommand: Equatable, Sendable {
    /// vcUserCamTarget and vcUserWatchTarget. The camera moves and turns there with its own inertia, unless the
    /// picture cuts.
    case shot(eye: SIMD3<Float>, target: SIMD3<Float>, cuts: Bool)
    /// The same with limits of its own for the way there.
    case slowShot(eye: SIMD3<Float>, target: SIMD3<Float>, cuts: Bool, limits: CameraLimits)
    /// A shot of which a scene may have chosen only one end.
    case part(SceneShot)
    /// vcReturnPreAutoCamWork. The road takes over again, from where the camera is or with a cut.
    case release(cuts: Bool)
}
