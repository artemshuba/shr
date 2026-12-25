/// How many flames sound at once as they catch fire, `D_800F2418` with func_800D5D48 and func_800D5E78.
struct FireVoices: Sendable {
    private static let count = 6
    /// How long a flame counts after its sound, Q12 seconds.
    private static let rest = 8192
    /// The count that leaves no room for another one.
    private static let limit = 2

    private var timers = [Int](repeating: 0, count: Self.count)
    /// A flame whose timer is above the first one counts twice, one above the second one once. Q12 seconds
    private var waits: SIMD2<Int>

    init(_ waits: SIMD2<Int>) { self.waits = waits }

    mutating func advance(_ delta: Int) {
        for index in timers.indices where timers[index] > 0 { timers[index] -= delta }
    }

    /// Whether another flame can sound now. If so, it counts from now on.
    mutating func take(_ random: inout CombatRandom) -> Bool {
        var free: Int?, load = 0
        for (index, timer) in timers.enumerated() {
            if timer <= 0 {
                free = index
            } else if timer > waits.x {
                load += 2
                waits.x = random.rand16(.fire) / 21 + 3276
            } else if timer > waits.y {
                load += 1
                waits.y = random.rand16(.fire) / 41 + 1638
            }
        }
        guard load < Self.limit, let free else { return false }

        timers[free] = Self.rest
        return true
    }
}
