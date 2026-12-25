/// How the Split Head circles Harry before an attack. Distances and times are Q12, angles 4096 to a turn.
struct SplitHeadRoam: Sendable {
    /// Seconds before it looks for another way.
    let patience: Int
    /// How far it looks to the side of Harry.
    let reach: Int
    let pace: SplitHeadPace
    /// Within this distance it backs away while Harry is ahead.
    let near: Int
    /// It does not back away from Harry unless it is off by more.
    let leastTurn: Int
    let acceleration, forward, backward: Int

    /// SplitHead_Control_2, before its head opens.
    static let closed = Self(
        patience: 2457, reach: 7372, pace: .steady, near: 23552, leastTurn: -1, acceleration: 3276, forward: 4915,
        backward: -4915)
    /// SplitHead_Control_5, once it has.
    static let open = Self(
        patience: 1638, reach: 8192, pace: .quick, near: 19660, leastTurn: 42, acceleration: 9830, forward: 9830,
        backward: -9830)
}
