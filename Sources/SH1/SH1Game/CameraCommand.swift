import simd

/// What a script tells the camera. It holds until the next command.
enum CameraCommand: Equatable, Sendable {
    /// vcUserCamTarget and vcUserWatchTarget. The camera moves and turns there with its own inertia, unless the
    /// picture cuts.
    case shot(eye: SIMD3<Float>, target: SIMD3<Float>, cuts: Bool)
    /// The same with a limit of its own for the turn to the side, in turns per second.
    case slowShot(eye: SIMD3<Float>, target: SIMD3<Float>, cuts: Bool, panLimit: Float)
    /// vcReturnPreAutoCamWork. The road takes over again, from where the camera is or with a cut.
    case release(cuts: Bool)
}
