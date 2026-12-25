import SH1Assets
import simd

/// The hits that drew blood lately, for optional effects that replace the original's spray.
///
/// ``CombatEffects`` keeps making its spray, drops and stains from the same hits. Recording one draws no random number.
package struct Wounds: Sendable {
    package struct Wound: Sendable {
        /// Counts up over the encounter.
        package let serial: Int
        package let blood: BloodSource
        /// 1 for a scratch to 5 for the worst.
        package let size: Int
        /// In the coordinates of the disc.
        package let point: SIMD3<Float>
        /// The middle of the wounded body.
        package let body: SIMD3<Float>
        /// The bullet that made it. `nil` for blades, blows and bites.
        package let bullet: Bullet?
        /// On ``Wounds/clock``.
        package let time: Double
    }

    package struct Bullet: Sendable {
        package let weapon: Weapon
        /// Its flight as a unit vector.
        package let way: SIMD3<Float>
    }

    /// More than two shotgun shells, and more than a saw cuts in a slow frame.
    private static let capacity = 48

    /// The latest ones, oldest first.
    package private(set) var latest = [Wound]()
    /// Seconds of combat so far. Pausing the game stops it, and a new encounter starts at zero.
    package private(set) var clock = 0.0
    /// When a scene last cut to another place, on ``clock``. Nothing from before it is left in the air.
    package private(set) var clearing: Double?
    private var nextSerial = 0

    mutating func advance(_ step: CombatStep) { clock += Double(step.delta) / 4096 }

    mutating func clear() {
        latest.removeAll()
        clearing = clock
    }

    mutating func add(
        at point: SIMD3<Float>, body: SIMD3<Float>, size: Int, blood: BloodSource, bullet: Bullet? = nil
    ) {
        if latest.count == Self.capacity { latest.removeFirst() }
        latest.append(
            Wound(
                serial: nextSerial, blood: blood, size: size, point: point, body: body, bullet: bullet, time: clock))
        nextSerial += 1
    }
}
