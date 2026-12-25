import SH1Assets

/// Damage stays pending until the current controller selects its multiplier.
/// Zero health persists through the fall. A negative value retires the slot.
struct AirHealth: Sendable {
    enum Hit: Int { case none, recoil, rear, stun, kill }

    /// Outdoors a bird falls with this much left, Q12.
    private static let usualFloor = 120 * 4096

    private(set) var value: Int
    private(set) var pending = 0
    private var attackID = 0
    /// The bird falls once it has no more than this, Q12. The one of the café fights to the end.
    var knockdown = Self.usualFloor

    init(_ raw: Int) { value = raw }

    /// AirScreamer_Init.
    init(_ species: AirSpecies = .airScreamer, difficulty: CombatDifficulty, random: inout CombatRandom) {
        let spread = species == .nightFlutter ? 300 : 100
        value = 380 * 4096 + random.randomQ12(.spawn) * spread
        if difficulty != .normal { value += random.randomQ12(.spawn) * 100 * difficulty.rawValue }
    }

    mutating func contact(_ amount: Int, attack: Int) {
        pending += amount
        attackID = attack
    }

    mutating func retire() { value = -1 }

    /// A bird on the floor of the café loses health on its own.
    mutating func bleed(_ amount: Int) { value = max(0, value - amount) }

    // AirScreamer_DamageTake. A kill result selects the stronger knockdown
    // branch even if there is HP left for a grounded finisher.
    mutating func take(_ multiplier: Int, heading: Int, injured: Bool, delta: Int, large: Bool = false) -> Hit {
        var damage = pending
        if large {
            switch attackID {
            case 1, 4: damage += damage / 2
            case 33, 34: damage /= 2
            default: break
            }
        }
        if value > 0 {
            pending = 0
            if injured { value = max(0, value - delta * 10) }
            damage = (damage * multiplier) >> 12
            value = max(0, value - damage)
        }
        guard damage > 0 || value <= 0 else { return .none }
        if value <= knockdown { return damage > 5 * 4096 ? .kill : .stun }
        let melee = (0..<30).contains(attackID)
        let slash = melee && [0, 2, 5, 6, 7].contains(attackID % 10)
        if !large && melee && !slash && abs(AimOffset.wrap(heading)) > 1365 { return .rear }
        if slash || damage > (large ? 45 : 20) * 4096 { return .recoil }
        return .none
    }
}

extension AirScreamer {
    /// Health a second.
    private static let bleeding = 10

    mutating func take(_ multiplier: Int, field: AirField, delta: Int) -> AirHealth.Hit {
        life.take(
            multiplier, heading: field.yaw - yaw,
            injured: clock.active && clock.motion == .injuredHover, delta: delta, large: role.isLeader)
    }

    mutating func damaged(_ kind: AirAttack, field: AirField, multiplier: Int, delta: Int) -> Bool {
        let response = take(multiplier, field: field, delta: delta)
        guard response != .none else { return false }
        let knockdown = response == .stun || response == .kill
        switch kind {
        case .standBite: change(knockdown ? .groundFall : .groundRecoil)
        case .hoverBite: change(knockdown ? .hoverFall : (response == .rear ? .injuredBite : .hoverRecoil))
        case .scratch: change(knockdown ? .glideFall : .glideRecoil)
        }
        pain = true
        return true
    }

    private mutating func recover(_ kind: AirAttack, random: inout CombatRandom) {
        let fraction = Int(Int32(truncatingIfNeeded: healthQ12 << 12)) / (380 * 4096)
        let bonus = alert ? 409 : 0
        if role.isLeader { callHelp(Self.injuryHelp, random: &random) }

        let roll = random.randomQ12(.decision)
        if sense.visible {
            if mode == 5 {
                change(kind.evade)
                if roll < fraction + bonus * 2 { mode = 3 }
            } else {
                change(kind.pursue)
                mode = roll <= fraction + bonus * 2 ? 3 : 5
            }
        } else if mode == 3 {
            change(kind.search)
            if roll < 2048 - bonus * 3 { mode = 2 }
        } else if mode == 5 {
            change(kind.evade)
            if roll < fraction { mode = 3 }
        } else if mode != 2 {
            recoverCalmly(kind, roll: roll, bonus: bonus, random: &random)
        } else {
            change(kind.investigate)
            if roll > fraction + bonus * 2 {
                mode = 5
            } else if random.randomQ12(.decision) < 1228 + bonus * 3 {
                mode = 3
            }
        }
    }

    /// A bird that had not chosen between attack and flight does so now.
    private mutating func recoverCalmly(_ kind: AirAttack, roll: Int, bonus: Int, random: inout CombatRandom) {
        let stays: Int, fights: Int
        if mode == 0 {
            let bonus = role.isLeader ? 4096 : bonus
            stays = 1638 + bonus * 3
            fights = 2457 + bonus * 2
        } else {
            stays = 819 + bonus * 5
            fights = 2048 + bonus * 3
        }

        change(roll < stays ? kind.investigate : kind.evade)
        mode = random.randomQ12(.decision) < fights ? 2 : 5
    }

    private mutating func injured(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        if step == 0 {
            timer = random.randomQ12(.decision) * 2 + 2048
            let direction = yaw + ((random.randomQ12(.steering) - 2048) >> 3)
            let p = positionQ12 &+ AirField.offset(16384, direction)
            setTarget(p, flying: true, field: field, vary: true, random: &random)
            step = 1
        } else if timer == 0 || AirField.length(target &- positionQ12) < 8192 {
            step = 0
        }
        let turn = angle(target), sign = abs(turn) <= 5 ? 0 : turn.signum()
        var drive = AirDrive(frames, 5, 19, 33)
        drive.forward.target /= 2
        drive.turn = .init(sign * (frames.drive[33].speed / 2), sign * frames.drive[33].acceleration, distance: turn)
        let hit = take(2457, field: field, delta: delta)
        if hit != .none { pain = true }
        if hit == .stun || hit == .kill { change(.hoverFall) }
        return drive
    }

    mutating func reaction(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        hasDetectedPlayer = true
        if control == .injuredHover { return injured(field, delta: delta, random: &random) }
        let kind: AirAttack, motion: AirScreamerMotion
        switch control {
        case .groundRecoil: (kind, motion) = (.standBite, .standRecoil)
        case .groundFall: (kind, motion) = (.standBite, .standFall)
        case .hoverRecoil: (kind, motion) = (.hoverBite, .hoverRecoil)
        case .injuredBite: (kind, motion) = (.hoverBite, .injuredBite)
        case .hoverFall:
            let weak = [.injuredHover, .injuredBite, .injuredFall].contains(clock.motion)
            (kind, motion) = (.hoverBite, weak ? .injuredFall : .hoverFall)
        case .glideRecoil: (kind, motion) = (.scratch, .glideRecoil)
        default: (kind, motion) = (.scratch, .glideFall)
        }
        let falling = control == .groundFall || control == .hoverFall || control == .glideFall
        let start = control == .groundRecoil ? 1 : 0
        if control == .groundRecoil && step == 0 {
            if sense.visible {
                _ = aim(kind, field: field, delta: delta, random: &random)
            } else {
                let p = positionQ12 &+ AirField.offset(16384, AirField.angle(field.player &- positionQ12))
                setTarget(p, flying: false, field: field, random: &random)
                sense.head = target
            }
            step = 1
        }
        var completed = false
        if step == start {
            if clock.active {
                clock.link(motion)
                step += 1
            }
        } else if step == start + 1 {
            if clock.motion != motion || clock.active {
                step += 1
                pain = true
            }
        } else {
            completed = clock.motion != motion || !clock.active
        }

        let look = angle(target) / 4
        let drive: AirDrive
        switch control {
        case .groundRecoil: drive = AirDrive(frames, 2, 11, 30, look: look)
        case .groundFall:
            let slide = clock.active && clock.motion == .standFall && clock.time > 64 * 4096
            drive = slide ? AirDrive(frames, 4, 11, 32) : AirDrive(frames, 2, 11, 30)
        case .hoverRecoil: drive = AirDrive(frames, 7, 20, 35, look: look)
        case .injuredBite, .hoverFall: drive = AirDrive(frames, 7, 19, 35)
        case .glideRecoil: drive = AirDrive(frames, 9, 27, 37, look: look)
        default: drive = shape == .gliding ? AirDrive(frames, 9, 26, 37) : AirDrive(frames, 2, 11, 30)
        }
        let response = take(2457, field: field, delta: delta)
        if falling {
            if completed {
                change(.grounded)
                mode = 1
            }
        } else if response == .stun || response == .kill {
            change(kind.fall)
            pain = true
        } else if control == .hoverRecoil && response == .rear {
            change(.injuredBite)
            pain = true
        } else if completed {
            if control == .injuredBite { change(.injuredHover) } else { recover(kind, random: &random) }
        }
        return drive
    }

    // sharedFunc_800D5F00. On a drop the body creeps toward the lowest
    // of eight neighbours until the collision floor supports the slot.
    private mutating func supported(_ field: AirField, delta: Int, random: inout CombatRandom) -> Bool {
        let floor = field.floor(positionQ12)
        guard movement.settled, positionQ12.y >= floor else { return false }
        var lowest = floor + 128
        var directions: [Int] = []
        for i in 0..<8 {
            let y = field.floor(positionQ12 &+ AirField.offset(512, i * 512))
            if y > lowest {
                directions.removeAll()
                lowest = y
            }
            if y == lowest { directions.append(i * 512) }
        }
        guard !directions.isEmpty else { return true }
        let angle = directions[(random.randomQ12(.steering) * directions.count) >> 12]
        let step = delta >> 1
        let offset = AirField.offset(step, angle) &+ [0, step, 0]
        let body = ActorCylinder(point: cylinder.point, bottom: cylinder.bottom, top: cylinder.top, radius: 0)
        let move = field.collision.combatMove(
            body, at: position, offset: offset, actors: field.bodies)
        positionQ12 &+= move.offset
        positionQ12.y = min(positionQ12.y, field.floor(positionQ12))
        return false
    }

    private mutating func die(random: inout CombatRandom) {
        life.retire()
        crossOff(random: &random)
    }

    /// sharedFunc_800D3DFC. The birds outside the maps have no row to cross off.
    mutating func crossOff(random: inout CombatRandom) {
        guard let returnChance else { return }

        isCrossedOff = random.randomQ12(.enemyState) >= returnChance
    }

    mutating func grounded(
        _ field: AirField, delta: Int, random: inout CombatRandom,
        spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> AirDrive {
        let drive = AirDrive(frames, 2, 11, 30)
        if step == 2 {
            _ = take(2048, field: field, delta: delta)
            if clock.motion != .throes { step = 0 }
            return drive
        }
        let ready = supported(field, delta: delta, random: &random)
        let ground = field.ground(positionQ12)
        if positionQ12.y >= 32768 || (ground.material == 7 && positionQ12.y >= ground.height) {
            die(random: &random)
        } else if healthQ12 <= 0 {
            if clock.active && clock.motion == .stunned && ready {
                life.retire()
                spill(.air, positionQ12, yaw, &random)
                crossOff(random: &random)
                step = 1
            }
        } else if take(4096, field: field, delta: delta) == .kill {
            if healthQ12 <= 0 {
                clock.link(.death)
            } else {
                clock.link(.throes)
                step = 2
            }
            pain = true
        } else if bleedsOut {
            life.bleed(delta * Self.bleeding)
        }
        return drive
    }
}
