import SH1Assets

/// Attack 49, a lunge at Harry's legs that does no damage by itself. It stops
/// on contact, like a bite.
struct StalkerGrab: Sendable {
    static let attack = MeleeSweep.Attack(
        49, 11...16, damage: 0, blood: 0, shock: 0, range: 1228...2457, size: [1638, 1638, 0])
    /// The attack is submitted on these keys only.
    static let keys = 472...476
    /// Level, at the height of the attack.
    private static let pitch = 1024

    private var sweep = MeleeSweep()

    /// `reach` and the height of `eye` come from the previous collision update.
    /// Without a `player`, once Harry is dead, it catches nothing.
    mutating func lands(
        _ clock: StalkerClock, position: SIMD3<Int>, reach: Int, eye: SIMD3<Float>, yaw: Int,
        player: BodyVolume?, collision: TownCollision, assets: StalkerAssets
    ) -> Bool {
        let playback = clock.playback
        guard playback.active, Self.keys.contains(playback.frame), let player else {
            sweep = MeleeSweep()
            return false
        }

        let impact = sweep.strike(
            Self.attack, offset: playback.frame - assets.tracks[playback.motion].keys.lowerBound,
            origin: position &+ [0, reach, 0], angles: CombatAngles(yaw: yaw, pitch: Self.pitch), eye: eye,
            target: player, collision: collision)
        return impact != nil
    }
}
