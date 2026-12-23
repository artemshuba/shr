import SH1Assets

/// AirScreamer_Update emits the previous flags first, then the current
/// animation key arms sounds for the next update. Events are ordered by
/// the PAL table, including a stop request before the death cry.
struct AirVoice: Sendable {
    private(set) var pending = 0
    private var grounded = false, stroke = false, leftPhase = false, rightPhase = false
    private var silent = false

    mutating func strike(_ kind: AirAttack) { pending |= kind == .scratch ? 2 : 1 }
    mutating func cry() { pending |= 1 << 2 }
    mutating func hurt(dead: Bool) { pending |= 1 << (dead ? 6 : 3) }
    mutating func call() { pending |= 1 << 4 }
    mutating func attack() { pending |= 1 << 5 }

    func emit(_ bank: [AirFrames.Sound], health: Int, play: (CombatSound.Sample, Int) -> Void) {
        guard pending != 0 else { return }
        var flags = pending
        if flags & 0x48 != 0 {
            flags = (flags & ~0x48) | (health > 0 ? 8 : 64)
        }
        if silent {
            flags &= ~0x7c
        } else if flags & 64 != 0 {
            flags &= ~0x3c
            play(.stop(bank[2].cue), 0)
        }
        for i in bank.indices where flags & (1 << i) != 0 {
            play(.cue(bank[i].cue), bank[i].volume)
        }
    }

    mutating func sample(_ key: AirFrames.Key, altitude: Int, material: Int) {
        let surface = material != 0 && material != 12
        let contact = altitude <= 614 && material != 7
        let onGround = key.flags & 1 != 0 && contact
        let flying = key.flags & 2 != 0
        let walking = key.flags & 3 == 0
        let left = walking && key.flags & 4 == 0
        let right = walking && !left
        let beat = key.flags & 128 != 0
        silent = silent || pending & 64 != 0
        pending = 0
        if beat && !stroke && flying { pending |= 1 << (key.flags & 64 == 0 ? 7 : 8) }
        if surface && material != 7 && altitude > 409 && ((left && !leftPhase) || (right && !rightPhase)) {
            pending |= 1 << 9
        }
        if surface && !grounded && onGround { pending |= 1 << 10 }
        stroke = beat
        grounded = onGround
        leftPhase = left
        rightPhase = right
    }
}
