import SH1Assets

/// Bullets and pellets that reached no enemy, for the optional ``SurfaceImpacts`` of the renderer.
///
/// The original does nothing with them, so recording one draws no random number and plays no sound.
package struct StrayShots: Sendable {
    package struct Shot: Sendable {
        /// Counts up over the encounter.
        package let serial: Int
        package let weapon: Weapon
        package let origin: SIMD3<Float>
        /// From the origin to the end of the weapon's range.
        package let delta: SIMD3<Float>
        /// On ``StrayShots/clock``.
        package let time: Double
    }

    /// Two shotgun shells, more than one frame can fire.
    private static let capacity = 24

    /// The latest shots, oldest first.
    package private(set) var shots = [Shot]()
    /// Seconds of combat so far. Pausing the game stops it.
    package private(set) var clock = 0.0
    private var nextSerial = 0

    mutating func advance(_ step: CombatStep) { clock += Double(step.delta) / 4096 }

    mutating func add(_ delta: SIMD3<Float>, from origin: SIMD3<Float>, weapon: Weapon) {
        if shots.count == Self.capacity { shots.removeFirst() }
        shots.append(Shot(serial: nextSerial, weapon: weapon, origin: origin, delta: delta, time: clock))
        nextSerial += 1
    }
}
