import Foundation
import SH1Assets
import SHCore
import simd

/// Where Harry's head is and what moves it. A camera that looks through his eyes follows it.
struct HeadView: Sendable {
    /// `HarryBone_Head`
    static let bone = 2
    /// vcMakeHeroHeadPos. The point above the joint, in the joint's space and then in the world, in metres.
    private static let joint = SIMD3<Float>(0, -0.1, 0), rise = SIMD3<Float>(0, 0.3, 0)
    /// How high it is before there is a pose, vcMoveAndSetCamera.
    private static let standing: Float = 1.9

    let position: SIMD3<Float>
    let angles: ViewAngles
    /// What his legs do. Nil while something else has his body.
    let motion: PlayerLocomotion.Motion?
    /// Whether he falls from an edge.
    var falls = false

    /// - Parameter place: The bone in the world.
    init(_ place: BonePlace, motion: PlayerLocomotion.Motion?) {
        let axes = SIMD3<Float>(1, -1, -1)
        position = (place.position + place.axes * Self.joint) * axes + Self.rise
        // The bone looks along its Z with Y down, and a camera along -Z with Y up.
        let rotation = simd_float3x3(
            simd_normalize(place.axes.columns.0) * axes, -simd_normalize(place.axes.columns.1) * axes,
            -simd_normalize(place.axes.columns.2) * axes)
        angles = ViewAngles(rotation: simd_quatf(rotation))
        self.motion = motion
    }

    /// A head that only looks where he goes.
    init(above subject: CameraSubject) {
        position = [subject.center.x, subject.floor + Self.standing, subject.center.y]
        angles = ViewAngles(yaw: subject.yaw, pitch: 0)
        motion = nil
    }
}
