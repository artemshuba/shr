import SH1Assets
import simd

/// The second half of Cybil's rescue, `func_800E3244` steps 22 to 27. Nobody is in the picture: the camera and the light
/// go around with the empty merry-go-round while the two talk.
///
/// Angles are 4096 units a turn, lengths Q12 metres on the disc's axes, with Y down.
struct RescueOrbit: Sendable {
    /// A point that turns with the merry-go-round.
    private struct Post {
        let radius: Int
        /// Behind the angle of the merry-go-round.
        let lag: Int
        let height: Int

        func point(at angle: Int) -> SIMD3<Int> {
            let center = MerryGoRound.center, angle = angle - lag
            return [
                (CombatAngles.sine(angle) * radius) >> 12 + center.x, height,
                (CombatAngles.sine(angle + 1024) * radius) >> 12 + center.y,
            ]
        }
    }

    private static let eye = Post(radius: 21299, lag: 0, height: -8192)
    private static let target = Post(radius: 15155, lag: 704, height: -4096)
    private static let lamp = Post(radius: 19660, lag: 896, height: -4096)
    /// `g_SysWork.lightRotation`. It shines down, and at the side that the camera sees.
    private static let beam = (pitch: -448, yaw: 2080)
    private static let unit = Float.pi / 2048

    let shot: SceneTrack.Shot
    let light: (position: SIMD3<Float>, direction: SIMD3<Float>)

    /// - Parameters:
    ///   - angle: How far the merry-go-round has turned.
    ///   - projection: The one of the last picture before. Nothing in these steps changes it.
    init(angle: Int, projection: Float) {
        shot = SceneTrack.Shot(
            eye: CombatSpace.world(Self.eye.point(at: angle)), target: CombatSpace.world(Self.target.point(at: angle)),
            projection: projection)
        light = (
            CombatSpace.world(Self.lamp.point(at: angle)),
            MapLamp.direction(
                pitch: Float(Self.beam.pitch) * Self.unit, yaw: Float((angle + Self.beam.yaw) & 4095) * Self.unit)
        )
    }
}
