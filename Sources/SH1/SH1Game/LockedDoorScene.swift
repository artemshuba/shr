/// MAP0_S00 callback 0, func_800D9610. The door rattles while Harry stands still.
struct LockedDoorScene: Sendable {
    /// Q12(0.1).
    private static let pause = 409

    private var steps = EventSteps()
    /// Whether the last tick started sound 1355.
    private(set) var rattles = false

    /// Returns true when Harry can move again.
    mutating func tick(raw: Int, player: inout TownPlayer, collision: TownCollision) -> Bool {
        player.update(Float(raw) / 4096, controls: [], running: false, collision: collision)
        rattles = steps.main == 0

        switch steps.main {
        case 0:
            steps.increment()
            fallthrough
        case 1:
            steps.wait(Self.pause, raw: raw)
            return false
        default:
            return true
        }
    }
}
