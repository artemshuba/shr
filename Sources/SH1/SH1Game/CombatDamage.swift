import SHCore
import SH1Assets

/// An entry link and an active Anim_PlayOnce row. Both use Q12 time.
/// The blend discards overshoot. Control reads the clamped key before
/// the next animation update, including on the terminal key.
struct CombatPlayback: Sendable {
    let clip: CombatClip
    private let linkRate: Int
    private(set) var blend = 0
    private(set) var time = 0

    init(_ clip: CombatClip, linkRate: Int) {
        self.clip = clip
        self.linkRate = linkRate
    }

    var active: Bool { blend == 4096 }
    var key: Int { clip.keys.lowerBound + (time >> 12) }
    var complete: Bool { active && key == clip.keys.upperBound }
    var pose: PoseSample {
        PoseSample(frame: key, next: min(key + 1, clip.keys.upperBound), fraction: Float(time & 4095) / 4096)
    }

    mutating func advance(delta: Int) {
        guard delta > 0 else { return }
        if active {
            time = min((clip.keys.count - 1) << 12, time + ((Int(clip.rate * 4096) * delta) >> 12))
        } else {
            blend = min(4096, blend + linkRate * delta)
        }
    }
}

/// MAP0_S00, Normal. An NPC writes damage at contact. Only the next
/// nonzero Player_Update may spend it. CharaFlag_Unk4 gates a new jump,
/// not damage already delivered by another attack.
struct PlayerInjury: Sendable {
    private(set) var health = 100 * 4096
    private(set) var pending = 0
    private(set) var attacker: Int?
    private(set) var protection: Int?
    private(set) var animation: CombatPlayback?
    private var cueActive = false

    var hp: Int { (max(0, health) + 4095) >> 12 }
    var dead: Bool { health <= 0 }
    var reacting: Bool { animation != nil && !dead }

    mutating func contact(_ damage: Int, from slot: Int) {
        guard damage > 0 && !dead else { return }
        pending += damage
        attacker = slot
    }

    // Player_ReceiveDamage uses the difference of the two actors' Q12
    // rotations. The MAP0_S00 remap table selects rows 210 through 213.
    static func reaction(_ heading: Int) -> CombatClip {
        switch heading & 4095 {
        case 512..<1536: CombatClip(777...789, 15)
        case 1536..<2560: CombatClip(718...732, 15)
        case 2560..<3584: CombatClip(758...770, 15)
        default: CombatClip(737...751, 15)
        }
    }

    /// The attacker's heading is read when Harry processes the contact.
    /// A gait link defers the attack. A hit during a torso reaction still
    /// spends HP, without replaying the cue or restarting the animation.
    mutating func receive(heading: Int, changingGait: Bool) -> Bool {
        guard pending != 0, !dead, !changingGait || reacting else { return false }
        let first = !reacting
        health -= 2 * pending
        pending = 0
        attacker = nil
        if health < 0 { health = -1 }
        if dead || first {
            let clip = dead ? CombatClip(678...713, 10) : Self.reaction(heading)
            animation = CombatPlayback(clip, linkRate: 10)
            cueActive = false
        }
        return first
    }

    /// Player_LogicUpdate increments timer_110 before the state switch.
    /// The torso branch sets the flag even on the poll returning to None.
    /// Normal control resumes on the following poll.
    mutating func advance(delta: Int) -> CombatCue? {
        guard delta > 0 else { return nil }
        if let protection {
            let elapsed = protection + delta
            self.protection = elapsed > 10240 ? nil : elapsed
        }
        guard let current = animation else { return nil }
        var cue: CombatCue?
        if dead {
            // func_80071620 uses one latch shared by the two sound keys.
            let offset = current.key - current.clip.keys.lowerBound
            let hit = offset == 12 || offset >= 32
            if hit && !cueActive { cue = offset == 12 ? .collapse : .ground }
            cueActive = hit
        } else {
            if protection == nil { protection = 0 }
            if current.complete {
                animation = nil
                return nil
            }
        }
        animation?.advance(delta: delta)
        return cue
    }
}
