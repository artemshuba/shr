import SHCore
import SH1Assets
import Foundation
import simd

/// Mouse and right stick input is a presentation offset. It cannot change which road wins,
/// advance a simulation step or feed a modified pose back into the camera.
package struct CameraLook: Sendable {
    /// Yaw and pitch at full tilt, in radians. The wide range applies while looking ahead.
    private static let glance = SIMD2<Float>(25, 12) * .pi / 180
    private static let wideGlance = SIMD2<Float>(60, 25) * .pi / 180
    /// How quickly a glance follows the stick, per second.
    private static let glanceRate: Float = 8

    let style: LookStyle
    private var offset = SIMD2<Float>.zero
    private var previousOffset = SIMD2<Float>.zero
    private var delay: Float = 0
    /// The part of the offset that camera-relative movement follows. A glance does not steer Harry.
    var steeringYaw: Float { style == .free ? offset.x : 0 }

    init(style: LookStyle) {
        self.style = style
    }

    /// Tilt of -1...1 for a raw right stick, per axis. Silent Hill 2 uses the travel from
    /// 38 to 104 of 128, silent-hill-2/src/Chacter/m3_play.c 527–576 in memory-of-alessa b4de4a3b.
    package static func tilt(rightStick stick: SIMD2<Float>) -> SIMD2<Float> {
        func travel(_ value: Float) -> Float {
            copysign(((abs(value) * 128 - 38) / (104 - 38)).clamped(0...1), value)
        }
        return SIMD2(travel(stick.x), travel(stick.y))
    }

    /// Moves toward the tilt and back to the shot when it ends.
    mutating func glance(_ tilt: SIMD2<Float>, wide: Bool, seconds dt: Float) {
        let range = wide ? Self.wideGlance : Self.glance
        let target = SIMD2(tilt.x.clamped(-1...1), -tilt.y.clamped(-1...1)) * range
        previousOffset = offset
        offset += (target - offset) * (1 - exp(-Self.glanceRate * dt))
        if target == .zero && simd_length_squared(offset) < 1e-8 { offset = .zero }
    }

    mutating func drag(horizontal: Float, vertical: Float) {
        offset.x = (offset.x - horizontal).wrapped
        offset.y = (offset.y + vertical).clamped(-1...1)
        previousOffset = offset
        delay = 1.3
    }

    mutating func advance(seconds dt: Float, moving: Bool) {
        previousOffset = offset
        delay = max(0, delay - dt)
        if delay == 0 && moving {
            offset *= exp(-9 * dt)
            if simd_length_squared(offset) < 1e-8 { offset = .zero }
        }
    }

    /// For camera-relative movement. Harry walks toward the view, so the shot swings to
    /// where the player already looks. That swing uses up the offset, and the picture stays still.
    mutating func advance(seconds dt: Float, moving: Bool, swing: Float) {
        previousOffset = offset
        delay = max(0, delay - dt)
        guard moving else { return }

        if swing * offset.x > 0 { offset.x -= swing.clamped(-abs(offset.x)...abs(offset.x)) }
        if delay == 0 { offset *= exp(-1.5 * dt) }
        if simd_length_squared(offset) < 1e-8 { offset = .zero }
    }

    func apply(
        to camera: CameraPose, player: TownPlayer, collision: TownCollision,
        fraction: Float = 1
    ) -> CameraPose {
        // Only interpolate automatic recentering. A drag resets both samples.
        let offset = previousOffset + (self.offset - previousOffset) * fraction
        guard offset != .zero else { return camera }
        var result = camera
        result.yaw += offset.x
        // A glance turns the camera in place, while the free look carries it around Harry.
        if style == .free && collision.location != .cafe && offset.x != 0 {
            let delta = camera.position - player.position
            let radius = hypot(delta.x, delta.z)
            let heading = SIMD2(-delta.x, -delta.z).yaw + offset.x
            let height = delta.y - 1
            let pitch = atan2(height, radius)
            let length = hypot(height, radius)
            let limit = collision.boomLength(
                from: player.position + [0, 1, 0], yaw: heading,
                pitch: pitch, length: length)
            // Ease out manual collision avoidance when restoring an authored
            // shot, even if a pole stands between the rail and Harry.
            let distance = length + (limit - length) * min(1, abs(offset.x) / 0.2)
            let scaled = SIMD2<Float>.forward(heading) * (distance * cos(pitch))
            result.position = player.position + SIMD3(-scaled.x, 1 + distance * sin(pitch), -scaled.y)
        }
        result.pitch = (camera.pitch + offset.y).clamped(-1.5...1.5)
        return result
    }
}
