import SH1Assets
import simd

/// What the weapons have blown into the air lately, for optional effects that replace the original's sprites.
///
/// ``CombatEffects`` keeps drawing its flash and smoke from the same shots. Recording one draws no random number.
package struct Discharges: Sendable {
    package enum Kind: Equatable, Sendable {
        /// A shot, with the way of the barrel as a unit vector.
        case shot(SIMD3<Float>)
        /// A puff from the motor of the chainsaw or the drill.
        case exhaust
    }

    package struct Discharge: Sendable {
        /// Counts up over the encounter.
        package let serial: Int
        package let kind: Kind
        package let weapon: Weapon
        /// The muzzle or the exhaust pipe, in the coordinates of the disc.
        package let point: SIMD3<Float>
        /// On ``Discharges/clock``.
        package let time: Double
    }

    /// More than a slow frame can produce.
    private static let capacity = 16

    /// The latest ones, oldest first.
    package private(set) var latest = [Discharge]()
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

    mutating func add(_ kind: Kind, of weapon: Weapon, at point: SIMD3<Float>) {
        if latest.count == Self.capacity { latest.removeFirst() }
        latest.append(Discharge(serial: nextSerial, kind: kind, weapon: weapon, point: point, time: clock))
        nextSerial += 1
    }
}
