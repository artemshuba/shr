import SHCore
import SH1Assets
import Foundation
import simd

/// Mouse input is a presentation offset. It cannot change which road wins,
/// advance a simulation step or feed a modified pose back into the camera.
struct CameraLook: Sendable {
    private var offset = SIMD2<Float>.zero
    private var previousOffset = SIMD2<Float>.zero
    private var delay: Float = 0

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

    func apply(to camera: CameraPose, player: TownPlayer, collision: TownCollision,
               fraction: Float = 1) -> CameraPose {
        // Only interpolate automatic recentering. A drag resets both samples.
        let offset = previousOffset + (self.offset - previousOffset) * fraction
        guard offset != .zero else { return camera }
        var result = camera
        result.yaw += offset.x
        if collision.location != .cafe && offset.x != 0 {
            let delta = camera.position - player.position
            let radius = hypot(delta.x, delta.z)
            let heading = SIMD2(-delta.x, -delta.z).yaw + offset.x
            let height = delta.y - 1
            let pitch = atan2(height, radius)
            let length = hypot(height, radius)
            let limit = collision.boomLength(from: player.position + [0,1,0], yaw: heading,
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
