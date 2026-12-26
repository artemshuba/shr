/// What of the picture is at its new place at once, without any inertia.
struct CameraCut: OptionSet, Sendable {
    /// VC_WARP_CAM_F
    static let eye = Self(rawValue: 1 << 0)
    /// VC_WARP_WATCH_F
    static let view = Self(rawValue: 1 << 1)
    /// The picture changes over to another one.
    static let all: Self = [.eye, .view]

    let rawValue: Int
}
