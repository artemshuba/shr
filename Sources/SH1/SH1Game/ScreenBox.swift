import SHCore
import simd

/// Vw_AabbVisibleInScreenCheck. The rectangle around the projected corners of
/// a box against the PAL screen, with 2 pixels to spare. It covers more than
/// the box, and corners behind the camera are left out.
///
/// The simulation always asks the original's screen. A wider window can show
/// what this calls hidden.
struct ScreenBox {
    /// Half the screen and the margin, pixels.
    private static let halfWidth: Float = 320 / 2 + 2
    private static let halfHeight: Float = (PALCamera.height / 2).rounded(.down) + 2
    /// The GTE clamps the projection distance over the depth, and then both
    /// screen coordinates.
    private static let nearest: Float = 2, edge: ClosedRange<Float> = -1024...1023
    /// Depths with a nonzero table entry, metres. An entry covers 4 Q8 units.
    private static let depths: Range<Float> = 4.0 / 256..<65532.0 / 256

    /// Native Q12 corners.
    let low, high: SIMD3<Int>

    init(_ low: SIMD3<Int>, _ high: SIMD3<Int>) {
        self.low = low
        self.high = high
    }

    func isVisible(from camera: CameraPose) -> Bool {
        let flat = SIMD2<Float>.forward(camera.yaw)
        let ahead = SIMD3(flat.x * cos(camera.pitch), -sin(camera.pitch), flat.y * cos(camera.pitch))
        let right = SIMD3(-flat.y, 0, flat.x)
        let down = simd_cross(ahead, right)

        var least = SIMD2<Float>(repeating: .infinity), most = -least
        for corner in 0..<8 {
            let point = SIMD3(
                corner & 1 == 0 ? low.x : high.x, corner & 2 == 0 ? low.y : high.y, corner & 4 == 0 ? low.z : high.z)
            let line = CombatSpace.world(point) - camera.position
            let depth = simd_dot(line, ahead)
            guard Self.depths.contains(depth) else { continue }

            let scale = min(Self.nearest, PALCamera.projection / 256 / depth) * 256
            let spot = simd_clamp(
                SIMD2(simd_dot(line, right), simd_dot(line, down)) * scale,
                SIMD2(repeating: Self.edge.lowerBound), SIMD2(repeating: Self.edge.upperBound))
            least = simd_min(least, spot)
            most = simd_max(most, spot)
        }
        let half = SIMD2(Self.halfWidth, Self.halfHeight)
        return all(most .>= -half) && all(least .<= half)
    }
}
