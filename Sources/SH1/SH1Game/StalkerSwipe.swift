import SH1Assets

/// The attack at the end of sharedFunc_800D6970, with Combat_AttackUpdate for
/// a slash. It passes through Harry instead of stopping on him. Every contact
/// takes the part of the damage that belongs to the time since the last check.
struct StalkerSwipe: Sendable {
    static let attack = MeleeSweep.Attack(
        48, 12...15, damage: 15, blood: 2, shock: 0, range: 2867...3686, size: [819, 819, 0])

    /// The attack is submitted on these keys only. Its window counts from the
    /// key that the swipe enters on, so a swipe from the last entry never hits.
    private static let keys = 60...65
    /// Joint of the striking arm and the point on it that the attack aims at. Q8.
    private static let arm = 6, claw = SIMD3(-5, 33, 37)

    private var sweep = MeleeSweep()
    /// End of the window that is already checked. Q12 keys.
    private var checked = 0
    private var finished = false
    /// Every contact bleeds, and a higher rate makes more of them. Blood waits
    /// for the PAL poll after the first, which keeps the original's amount.
    private var bled = false

    /// `reach` and the height of `eye` come from the previous collision update.
    /// Without a `player`, once Harry is dead, the window runs on and nothing hits.
    mutating func advance(
        _ clock: StalkerClock, pose: EnemyPose, position: SIMD3<Int>, reach: Int, eye: SIMD3<Float>,
        player: BodyVolume?, collision: TownCollision, poll: Bool, assets: StalkerAssets
    ) -> EnemyStrike? {
        if poll { bled = false }
        let playback = clock.playback
        guard playback.active, playback.motion == .swipe, Self.keys.contains(playback.frame) else {
            self = Self()
            return nil
        }

        let window = Self.attack.window
        let start = window.lowerBound << 12, end = window.upperBound << 12
        let first = assets.tracks[.swipe].keys.lowerBound + clock.entry
        let time = min(end, playback.time - (first << 12))
        guard !finished, time >= start else { return nil }

        let share = (time - max(start, checked)) / ((window.count - 1) * MeleeSweep.steps)
        checked = time
        finished = time == end

        let origin = position &+ [0, reach, 0]
        let hits = sweep.slash(
            Self.attack, origin: origin, angles: Self.aim(pose, from: origin), eye: eye, target: player,
            collision: collision)
        guard !hits.isEmpty else { return nil }

        // A check at the very start of the window does no damage and no blood.
        let bleeds = !bled && share > 0
        if bleeds { bled = true }
        return EnemyStrike(
            attack: Self.attack, points: hits.flatMap(\.contacts).map(\.point), share: share, sound: .bite,
            bleeds: bleeds)
    }

    /// From the Stalker's axis at the height of the attack towards its claw.
    static func aim(_ pose: EnemyPose, from origin: SIMD3<Int>) -> CombatAngles {
        let line = pose.joint(arm, point: claw) &- origin
        let bearing = EnemyBearing(SIMD3(-line.x, 0, -line.z), yaw: 0)
        return CombatAngles(
            yaw: CombatAngles.angle(line.x, line.z), pitch: CombatAngles.angle(bearing.distance, line.y))
    }
}
