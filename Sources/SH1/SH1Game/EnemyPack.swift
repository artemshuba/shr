/// State that the slots of one encounter share.
struct EnemyPack: Sendable {
    /// A Creeper's signal and the Q12 point it came from.
    struct Call {
        let signal: CreeperControl.Signal
        let origin: SIMD3<Int>
    }

    /// Creepers that still have to answer a call, a counter in MAP5_S00.
    var pendingReplies = 0
    /// Where the Stalkers expect Harry.
    private(set) var foresight = StalkerForesight()
    private var call: Call?
    /// Slots that set CharaGroupFlag_0. One keeps it after its hold was interrupted.
    private var grabbers = Set<Int>()
    /// Slots whose bird wants a smaller one beside it.
    private var callers = Set<Int>()
    /// Native Q12 positions of the puppets that can still fight, by slot.
    private var puppets: [Int: SIMD3<Int>] = [:]

    /// A Stalker reaches for Harry's legs or holds them, so no other may.
    var grabbed: Bool { !grabbers.isEmpty }

    /// Before the slots of an update.
    mutating func watch(_ player: TownPlayer, step: CombatStep) {
        let point = CombatSpace.native(player.position)
        foresight.follow([point.x, point.z], step: step)
    }

    mutating func mark(_ slot: Int, grabbing: Bool) {
        if grabbing { grabbers.insert(slot) } else { grabbers.remove(slot) }
    }

    /// A slot without a position does not count.
    mutating func place(_ slot: Int, puppetAt position: SIMD3<Int>?) {
        puppets[slot] = position
    }

    /// sharedFunc_800CF90C. Whether another puppet stands within 4 m.
    func hasPuppet(near point: SIMD3<Int>, besides slot: Int) -> Bool {
        let radius = 16384
        return puppets.contains { other, position in
            let x = abs(position.x - point.x), z = abs(position.z - point.z)
            guard other != slot, x <= radius, z <= radius else { return false }

            return ((x * x) >> 12) + ((z * z) >> 12) <= (radius * radius) >> 12
        }
    }

    /// Forgets the enemy that had a slot.
    mutating func leave(_ slot: Int) {
        grabbers.remove(slot)
        callers.remove(slot)
        puppets[slot] = nil
    }

    mutating func callHelp(for slot: Int) { callers.insert(slot) }

    mutating func takeCallers() -> [Int] {
        defer { callers = [] }
        return callers.sorted()
    }

    mutating func send(_ call: Call) {
        self.call = call
    }

    mutating func takeCall() -> Call? {
        defer { call = nil }
        return call
    }
}
