/// Shares a rate of the original among the shorter steps between two PAL polls.
///
/// The original cuts the product of a rate and a frame down to a whole unit. At 120 Hz the cut would come five
/// times as often and cost a slow turn a third of its rate.
struct PollMeter: Sendable {
    /// Q12 seconds from the last poll to the start and to the end of the current step.
    private var start = 0, end = 0

    mutating func advance(_ step: CombatStep) {
        start = step.control > 0 ? 0 : end
        end = start + step.delta
    }

    /// What the current step adds at a rate in units a second.
    func amount(_ rate: Int) -> Int { ((end * rate) >> 12) - ((start * rate) >> 12) }
}
