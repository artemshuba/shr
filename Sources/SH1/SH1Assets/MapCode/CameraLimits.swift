/// How fast a scene lets the camera follow what it asks for.
package struct CameraLimits: Equatable, Sendable {
    package struct Axis: Equatable, Sendable {
        /// A second for the speed.
        package var acceleration: Float
        /// A second.
        package var speed: Float
    }

    /// Across the ground and up, in metres: `VC_CAM_MV_PARAM`, by default `cam_mv_prm_user`.
    package struct Move: Equatable, Sendable {
        package var ground = Axis(acceleration: 10, speed: 6), rise = Axis(acceleration: 3, speed: 2)
    }

    /// Up and to the side, in turns: `VC_WATCH_MV_PARAM`, by default `deflt_watch_mv_prm`.
    package struct Turn: Equatable, Sendable {
        package var tilt = Axis(acceleration: 1.2, speed: 0.22), pan = Axis(acceleration: 2.2, speed: 0.7)
    }

    package var move = Move(), turn = Turn()

    package init() {}
}
