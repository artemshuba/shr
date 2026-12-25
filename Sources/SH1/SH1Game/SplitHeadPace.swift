/// How fast the Split Head turns, and how far off it lets itself be before it does.
struct SplitHeadPace: Equatable, Sendable {
    /// Of 4096 a turn, in a second.
    let rate: Int
    /// The two divisors of TIMESTEP_ANGLE.
    private let share, shift: Int

    /// 45 degrees.
    static let quick = Self(rate: 512, share: 1, shift: 4)
    /// 30 degrees.
    static let steady = Self(rate: 341, share: 3, shift: 3)
    /// 15 degrees.
    static let slow = Self(rate: 170, share: 3, shift: 4)

    func threshold(_ delta: Int) -> Int { ((delta / share) >> shift) + 1 }
}
