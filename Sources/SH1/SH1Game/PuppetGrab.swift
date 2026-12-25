import SH1Assets

/// Attack 56, a grab around Harry's torso that does no damage. It stops on contact.
struct PuppetGrab: Sendable {
    static let attack = MeleeSweep.Attack(
        56, 0...99, damage: 0, blood: 0, shock: 0, range: 0...0, size: [819, 819, 819])

    private var sweep = MeleeSweep()

    /// Both attacks point straight ahead of the body.
    static func level(_ yaw: Int) -> CombatAngles { CombatAngles(yaw: yaw, pitch: 1024) }

    /// Whether this update caught Harry. Without a `player`, once he is dead, it catches nothing.
    mutating func lands(
        _ clock: PuppetPlayback, tracks: EnemyTracks<PuppetMotion>, hand: SIMD3<Int>, yaw: Int, eye: SIMD3<Float>,
        player: BodyVolume?, collision: TownCollision
    ) -> Bool {
        guard clock.active, let player else {
            sweep = MeleeSweep()
            return false
        }

        let impact = sweep.strike(
            Self.attack, offset: clock.frame - tracks[clock.motion].keys.lowerBound, origin: hand,
            angles: Self.level(yaw), eye: eye, target: player, collision: collision)
        return impact != nil
    }
}
