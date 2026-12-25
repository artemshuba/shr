import SHCore
import simd

/// Where the weather falls: around a point ahead of the camera, as |x| + |z|.
struct WeatherView {
    /// Metres ahead of the camera.
    private static let lead: Float = 3
    /// Particle_CameraMovedCheck. A camera that jumps further than this in one picture scatters the particles anew.
    private static let jump: (distance: Float, angle: Float) = (10_000 / 4096, .pi / 4)

    let eye: SIMD2<Float>
    private let yaw: Float

    var center: SIMD2<Float> { eye + SIMD2(sin(yaw), -cos(yaw)) * Self.lead }

    init(_ camera: CameraPose) {
        eye = [camera.position.x, camera.position.z]
        yaw = camera.yaw
    }

    func jumped(from last: WeatherView) -> Bool {
        simd_distance(center, last.center) > Self.jump.distance || abs((yaw - last.yaw).wrapped) > Self.jump.angle
    }

    /// - Parameter reach: In metres.
    func isOutside(_ place: SIMD2<Float>, reach: Int) -> Bool {
        let offset = place - center
        return abs(offset.x) + abs(offset.y) > Float(reach)
    }

    /// The other side of the middle.
    func mirrored(_ place: SIMD2<Float>) -> SIMD2<Float> { 2 * center - place }

    /// Particle_PositionRandomize. The sum of two draws favors the middle of the reach.
    /// - Parameters:
    ///   - reach: In metres. The draws have 15 bits, so they cover no more than 8 m evenly.
    ///   - scale: Spreads the places over a wider area.
    ///   - shared: One of the two draws. The caller has made it before.
    func randomPlace(
        reach: Int, scale: Float = 1, shared: Int, random: inout CombatRandom
    ) -> SIMD2<Float> {
        let reach = reach * 4096
        let x = shared % reach + random.rand16(.spawn) % reach - reach
        let depth = reach - abs(x)
        guard depth > 0 else { return center + SIMD2(Float(x) / 4096, 0) * scale }

        let z = shared % depth + random.rand16(.spawn) % depth - depth
        return center + SIMD2(Float(x), -Float(z)) / 4096 * scale
    }
}
