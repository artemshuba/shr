import SH1Assets
import SHCore
import simd

/// The burning pit in the middle of the boiler room, with the two rings that turn in it. Map_WorldObjectsInit and
/// Map_WorldObjectsUpdate of MAP1_S05.
package struct FirePit: Sendable {
    /// The middle of the pit on the floor.
    package static let center = SIMD3<Float>(19.7, 0, 19.1)
    /// The ring over the fire and the ball under the floor.
    package static let wheel = SIMD3<Float>(19.7, 0.06, 19.1), sphere = SIMD3<Float>(19.7, -1.58, 19.1)
    /// How far they turn in a PAL picture, in 1/4096 of a turn. 15 and -90 degrees a second, both rounded down.
    private static let wheelStep = 6, sphereStep = -41
    private static let turn = 4096
    /// Sound 1478 at Q8(0.5), silent from this many metres on.
    private static let source = SIMD3<Float>(19.7, 1.5, 19.1)
    private static let volume = 128
    private static let range: Float = 16

    /// Elapsed Q12 seconds, until both parts are back at the start.
    private var time = 0
    private var fire = PitFire()
    /// The story lights it, sharedData_800D8568.field_1.
    var isBurning = true

    package var particles: [FireParticle] { isBurning ? fire.shown(around: Self.center) : [] }
    /// Radians, as Harry's.
    package var wheelYaw: Float { Self.angle(time * Self.wheelStep) }
    package var sphereYaw: Float { Self.angle(time * Self.sphereStep) }

    static func mix(player: SIMD3<Float>, camera: CameraPose) -> CombatMix {
        CombatMix(loopAt: source, volume: volume, range: range, player: player, camera: camera)
    }

    private static func angle(_ steps: Int) -> Float {
        let turn = Self.turn * PitFire.picture
        return Float(steps % turn) / Float(turn) * 2 * .pi
    }

    /// - Parameter raw: Elapsed Q12 seconds.
    mutating func update(raw: Int) {
        time = (time + raw) % (Self.turn * PitFire.picture)
        fire.update(raw: raw)
    }
}
