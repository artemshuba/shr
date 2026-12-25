import SH1Assets

/// Attacks 57 and 58, a slash that passes through Harry. Every contact takes the part of the damage and of the shove
/// that belongs to the time since the last check.
struct PuppetSlash: Sendable {
    static let nurse = attack(57, damage: 25), doctor = attack(58, damage: 33)

    private var sweep = MeleeSweep()
    /// End of the window that is already checked. Q12 keys.
    private var checked = 0
    private var finished = false
    /// Every contact bleeds, and a higher rate makes more of them. Blood waits
    /// for the PAL poll after the first, which keeps the original's amount.
    private var bled = false
    /// What the last shove has lost to whole units, Q24. The parts are small at a higher rate.
    private var rest = SIMD3<Int>.zero

    /// The rows have no range, so only the size of the hit box around the hand counts.
    private static func attack(_ id: Int, damage: Int) -> MeleeSweep.Attack {
        MeleeSweep.Attack(id, 17...22, damage: damage, blood: 2, shock: 1024, range: 0...0, size: [819, 819, 819])
    }

    static func isAttack(_ id: Int) -> Bool { id == nurse.rawValue || id == doctor.rawValue }

    /// Without a `player`, once Harry is dead, the window runs on and nothing hits.
    mutating func advance(
        _ attack: MeleeSweep.Attack, clock: PuppetPlayback, tracks: EnemyTracks<PuppetMotion>, hand: SIMD3<Int>,
        yaw: Int, eye: SIMD3<Float>, player: BodyVolume?, collision: TownCollision, poll: Bool
    ) -> EnemyStrike? {
        if poll { bled = false }
        guard clock.active, clock.motion == .slash || clock.motion == .slashSlowly else {
            self = Self()
            return nil
        }

        let start = attack.window.lowerBound << 12, end = attack.window.upperBound << 12
        let time = min(end, clock.time - (tracks[clock.motion].keys.lowerBound << 12))
        guard !finished, time >= start else { return nil }

        let share = (time - max(start, checked)) / ((attack.window.count - 1) * MeleeSweep.steps)
        checked = time
        finished = time == end

        let hits = sweep.slash(
            attack, origin: hand, angles: PuppetGrab.level(yaw), eye: eye, target: player, collision: collision)
        guard !hits.isEmpty else { return nil }

        // A check at the very start of the window does no damage and no blood.
        let bleeds = !bled && share > 0
        if bleeds { bled = true }

        let push = hits.reduce(rest) { $0 &+ CombatSpace.native($1.impulse) &* share }
        rest = push & 4095
        return EnemyStrike(
            attack: attack, points: hits.flatMap(\.contacts).map(\.point), share: share, sound: .bite, bleeds: bleeds,
            push: push &>> 12)
    }
}
