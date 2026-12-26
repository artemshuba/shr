import Foundation
import SH1Assets
import simd

/// Signed speed along one axis. Acceleration is bounded even when changing
/// direction. Only velocity towards the target is limited by the distance left.
struct CameraAxis: Sendable {
    private var speed: Float = 0

    mutating func advance(
        error: Float, acceleration: Float, maximum: Float,
        braking: Float, seconds dt: Float
    ) -> Float {
        speed += (error >= 0 ? acceleration : -acceleration) * dt
        speed = speed.clamped(-maximum...maximum)
        let limit = error * braking
        speed = error >= 0 ? min(speed, limit) : max(speed, limit)
        return speed * dt
    }
}

struct CameraMotion: Sendable {
    private(set) var eye = SIMD2<Float>.zero
    private(set) var height: Float = 0
    var position: SIMD3<Float> { [eye.x, height, eye.y] }
    private var velocity = SIMD2<Float>.zero
    private var vertical = CameraAxis()

    /// vcRenewalCamData
    mutating func move(
        to point: SIMD2<Float>, height y: Float, limits: CameraLimits = CameraLimits(), cut: Bool, seconds dt: Float
    ) {
        if cut {
            eye = point
            height = y
            velocity = .zero
            vertical = CameraAxis()
            return
        }
        // vwRenewalXZVelocityToTargetPos limits forward travel and lateral
        // drift independently. A 10 cm tolerance keeps a stationary eye still.
        let v = point - eye
        let distance = simd_length(v)
        let forward: SIMD2<Float> = distance > 0 ? v / distance : [0, -1]
        let right = SIMD2(-forward.y, forward.x)
        let motion = (velocity + forward * (limits.move.ground.acceleration * dt)).limited(to: limits.move.ground.speed)
        let limit = max(0, distance - 0.1) * limits.move.ground.acceleration * 0.4
        let side = simd_dot(motion, right).clamped((-limit / 2)...(limit / 2))
        velocity = forward * min(simd_dot(motion, forward), limit)
        velocity += right * (side - side.clamped((-12 * dt)...(12 * dt)))
        eye += velocity * dt
        height += vertical.advance(
            error: y - height, acceleration: limits.move.rise.acceleration, maximum: limits.move.rise.speed,
            braking: limits.move.rise.acceleration, seconds: dt)
    }
}
