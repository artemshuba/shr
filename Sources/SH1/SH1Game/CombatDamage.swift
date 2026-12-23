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

/// An NPC writes damage at contact. Only the next
/// nonzero Player_Update may spend it. CharaFlag_Unk4 gates a new jump,
/// not damage already delivered by another attack.
struct PlayerInjury: Sendable {
    let difficulty: CombatDifficulty
    let location: Location

    init(difficulty: CombatDifficulty = .normal, location: Location = .opening) {
        self.difficulty = difficulty
        self.location = location
    }

    private(set) var health = 100 * 4096
    private(set) var pending = 0
    private(set) var attacker: Int?
    private(set) var hurtSound = CombatCue.bite
    private(set) var protection: Int?
    private(set) var animation: CombatPlayback?
    private var cueActive = false
    private var pendingAttack = 43
    private(set) var headReaction = false
    private(set) var footBank = false

    var hp: Int { (max(0, health) + 4095) >> 12 }
    var dead: Bool { health <= 0 }
    var reacting: Bool { animation != nil && !dead }

    mutating func contact(_ damage: Int, from slot: Int, sound: CombatCue = .bite, attack: Int = 43) {
        guard damage > 0 && !dead else { return }
        pending += damage
        attacker = slot
        hurtSound = sound
        pendingAttack = attack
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
        health -= difficulty.damage(pending, at: location)
        pending = 0
        attacker = nil
        if health < 0 { health = -1 }
        if dead || first {
            // Player_ReceiveDamage uses the strike ID, independently
            // of the hurt cue (40 and 41 play the same sound).
            headReaction = !dead && (pendingAttack == 41 || pendingAttack == 42)
            let clip: CombatClip
            if dead {
                clip = CombatClip(678...713, 10)
            } else {
                footBank = pendingAttack == 53
                if footBank {
                    // player_control.c 7329, 2421. The unsigned cutoff
                    // is Q12_ANGLE(179.95), one unit short of half a turn.
                    clip = CombatClip((heading & 4095) < 2047 ? 816...830 : 801...815, 18)
                } else {
                    clip = headReaction ? CombatClip(801...815, 15) : Self.reaction(heading)
                }
            }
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
            self.protection = elapsed > difficulty.protection ? nil : elapsed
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
                headReaction = false
                footBank = false
                return nil
            }
        }
        animation?.advance(delta: delta)
        return cue
    }
}

/// func_80070DF0. The selector arms a full-body action, then the
/// controller reads the incoming key on each positive update. The right
/// foot sampled after animation is the origin of the next facing check.
struct FinisherPlayback: Sendable {
    let move: FinishingMove
    private(set) var playback: CombatPlayback
    private(set) var released = false
    private(set) var box = SIMD2<Int>.zero // Q12 X/Z in game space
    private let fromKey: Int

    init(_ move: FinishingMove, from key: Int) {
        self.move = move
        playback = CombatPlayback(move.clip, linkRate: 5)
        fromKey = key
    }

    var slot: Int? { released ? nil : move.slot }
    var strike: MeleeSweep.Attack { move.action == .kick ? .kick : .stomp }
    var footPose: PoseSample {
        if playback.active { return playback.pose }
        return PoseSample(frame: fromKey, next: playback.key, fraction: Float(playback.blend) / 4096)
    }

    // Lateral displacements in centimetres. The outer cylinder stays put.
    private static let kick = [0,0,1,2,3,4,6,8,10,12,14,16,18,20,22,20,18,16,14,10,8,6,4,3,2,1,0,0]
    private static let stomp = [0,0,1,3,5,7,9,11,13,15,17,18,17,15,12,8,4,0]

    mutating func advance(_ time: CombatStep, heading: Int, bearing: Int) -> (yaw: Int, offset: Int?) {
        guard time.delta > 0 && !released else { return (heading, nil) }
        var yaw = heading & 4095
        let error = AimSteering.difference(yaw, bearing & 4095)
        // 8.5 degrees truncates to 96. There is no snap inside this band.
        if time.control > 0 && abs(error) >= 96 { yaw = (yaw + error.signum() * 96) & 4095 }
        let offset = playback.key - playback.clip.keys.lowerBound
        let check = playback.active && strike.window.contains(offset)
        if playback.complete {
            released = true
            box = .zero
        } else if playback.active {
            let cm = move.action == .kick ? Self.kick[offset] : Self.stomp[offset]
            let side = -(cm * 4096 / 100)
            box.x = (side * CombatAngles.sine(yaw + 1024)) >> 12
            box.y = -((side * CombatAngles.sine(yaw)) >> 12)
        }
        playback.advance(delta: time.delta)
        return (yaw, check ? offset : nil)
    }
}
