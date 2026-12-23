import Foundation
import SHCore
import simd

/// The camera in front of Harry while he runs after Cheryl through the alley. func_800DCA30.
struct AlleyChaseCamera: Sendable {
    /// Whether it ran ahead of Harry on the last tick. The original starts with it set, so the first of these shots
    /// moves on from the one of the entrance instead of cutting.
    private var isRunning = true

    mutating func command(at point: SIMD2<Float>, yaw: Float) -> CameraCommand {
        let x = point.x, z = point.y, wasRunning = isRunning
        if z > -48 && x > -59 {
            isRunning = false
            return .shot(eye: [-60.55, 0.51, -47.63], target: [-56.91, 1.26, -46.14], cuts: wasRunning)
        }

        isRunning = z > -100 || (z > -121 && x < -58)
        guard isRunning else { return .release(cuts: wasRunning) }

        let ahead = cos(yaw)
        return .shot(
            eye: [min(-61.5, max(-63.5, x)), 1.8 - 0.2 * ahead, z - (2 * ahead + 4)], target: [x, 0.7, z + 5],
            cuts: !wasRunning)
    }
}
