import SH1Assets

/// What only the overlay of MAP0_S01 has: the flight that the scenes direct, and a fight without a way out.
extension AirScreamer {
    /// Q12 metres and seconds, and angles of 4096 a turn.
    private enum Fight {
        /// The bird stays where it has broken in for this long, unless Harry aims at it or gets away.
        static let ambushTime = 4 * 4096, ambushRange = 26624
        /// How far it keeps from the glass.
        static let ambushStep = 4096
        static let pursuitTime = 6144, reached = 2048
        static let withdrawalTime = 2 * 4096, withdrawalRange = 2 * 4096
        /// Where a bite begins: above and below the beak, beyond the body, and to the sides.
        static let rise = -818...3275, margin = 614, turn = -91..<91
        /// The shares of damage that count, Q12.
        static let bitingShare = 4915, fallingShare = 2457
    }

    /// The steps of the scripted flight, by the numbers of AirScreamer_Control_1.
    private enum Flight {
        static let waits = 1, glides = 3, slows = 5, arrives = 6, attacks = 7
    }

    // MARK: - Scenes

    /// func_800D3AC0, on with the flight: up from the window, or from gliding to hovering.
    mutating func continueFlight() {
        guard [Flight.waits, Flight.glides, Flight.slows].contains(step) else { return }

        step += 1
    }

    /// func_800D3A3C. The bird glides from the start.
    mutating func startGliding() {
        clock = AirPlayback(.glide)
        step = Flight.glides
    }

    /// func_800D39F4. The next update begins the fight.
    mutating func startFight() {
        clock = AirPlayback(.hover)
        step = Flight.attacks
    }

    /// Puts the bird where a scene has it.
    mutating func stage(at point: Vector, yaw: Int, pitch: Int) {
        positionQ12 = point
        movement.yaw = yaw
        movement.pitch = pitch
        updatePose(isStaged: true)
    }

    /// AirScreamer_Control_1. A scene places the bird, which only beats its wings.
    mutating func fly(_ field: AirField, delta: Int) {
        switch step {
        case 0:
            clock = AirPlayback(.standing)
            step = Flight.waits
        case Flight.waits + 1:
            clock = AirPlayback(.launch)
            step = Flight.glides
        case Flight.glides + 1:
            clock = AirPlayback(.glideToHover)
            step = Flight.slows
        case Flight.arrives:
            if hovering { step = Flight.attacks }
        case Flight.attacks: breakIn()
        default: break
        }
        switch step {
        case Flight.waits, Flight.glides: isMuted = true
        case Flight.slows: isMuted = false
        default: break
        }

        clock.advance(
            delta: delta,
            driver: AirPlayback.Driver(
                control: control, forward: movement.forward, turn: movement.yawSpeed, fall: movement.fall,
                altitude: field.floor(positionQ12) - positionQ12.y))
        updatePose(isStaged: true)
        hull = AirHull(pose: pose, position: positionQ12, shape: shape, frames: frames)
    }

    /// AirScreamer_Control_0 with spawn step 13.
    private mutating func breakIn() {
        control = .cafeAmbush
        step = 0
        mode = 2
        isMuted = false
        clock = AirPlayback(.hoverBite)
    }

    // MARK: - Fight

    /// Controls 46 to 51.
    mutating func fightInCafe(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        switch control {
        case .cafeAmbush: ambush(field, delta: delta, random: &random)
        case .cafePursue: pursueInCafe(field, delta: delta, random: &random)
        case .cafeWithdraw: withdrawInCafe(field, delta: delta, random: &random)
        case .cafeBite: biteInCafe(field, delta: delta, random: &random)
        case .cafeRecoil: recoilInCafe(field, delta: delta)
        default: fallInCafe(field, delta: delta)
        }
    }

    private func range(to field: AirField) -> Int { AirField.length(field.player &- positionQ12) }

    /// The common ending of the controls in the air.
    private mutating func reacts(_ field: AirField, share: Int = 4096, delta: Int) -> Bool {
        switch take(share, field: field, delta: delta) {
        case .none: return false
        case .recoil, .rear: change(.cafeRecoil)
        case .stun, .kill: change(.cafeFall)
        }
        pain = true
        return true
    }

    private mutating func ambush(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        if step == 1, hovering {
            step = 2
            timer = Fight.ambushTime
        } else if step == 0, clock.active, clock.motion == .hoverBite {
            step = 1
            timer = Fight.ambushTime
            voice.attack()
        }

        let ahead = AirField.offset(Fight.ambushStep, AirField.angle(field.player &- positionQ12))
        setTarget(positionQ12 &+ ahead, flying: true, field: field, vary: true, random: &random)
        let drive = facePoint(.hoverBite, field)
        guard !reacts(field, delta: delta) else { return drive }

        if timer == 0 || field.targeted || range(to: field) > Fight.ambushRange {
            change(.cafePursue)
            voice.call()
        }
        return drive
    }

    private mutating func pursueInCafe(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        if step == 0 {
            timer = Fight.pursuitTime
            step = 1
        } else if remaining < Fight.reached {
            step = 0
        }

        _ = aim(.hoverBite, field: field, delta: delta, random: &random)
        let drive = steer(.hoverBite, field)
        guard !reacts(field, delta: delta) else { return drive }

        if Fight.rise.contains(target.y - positionQ12.y), remaining < hull.outer + Fight.margin,
            Fight.turn.contains(angle(target))
        {
            change(.cafeBite)
        }
        return drive
    }

    private mutating func withdrawInCafe(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        if step == 0 {
            timer = Fight.withdrawalTime
            step = 1
        }

        _ = aim(.hoverBite, field: field, delta: delta, random: &random)
        let drive = steer(.hoverBite, field, retreat: true)
        guard !reacts(field, delta: delta) else { return drive }

        if timer == 0 || range(to: field) > Fight.withdrawalRange { change(.cafePursue) }
        return drive
    }

    private mutating func biteInCafe(_ field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        let previous = step
        let result = AirAttack.hoverBite.prepare(&clock, step: &step, hit: strike.hit)
        if previous == 2 && step == 3 { voice.attack() }

        _ = aim(.hoverBite, field: field, delta: delta, random: &random)
        let drive = AirDrive.strike(
            .hoverBite, angle: angle(target), rise: target.y - positionQ12.y, frames: frames)
        guard !reacts(field, share: Fight.bitingShare, delta: delta) else { return drive }

        switch result {
        case .stay: break
        case .missed: change(random.randomQ12(.decision) >= 2048 ? .cafePursue : .cafeWithdraw)
        case .connected: change(.cafeWithdraw)
        }
        return drive
    }

    private mutating func recoilInCafe(_ field: AirField, delta: Int) -> AirDrive {
        let isOver = plays(.hoverRecoil)
        let drive = AirDrive(frames, 7, 20, 35, look: angle(target) / 4)
        let hit = take(Fight.fallingShare, field: field, delta: delta)
        if hit == .stun || hit == .kill {
            change(.cafeFall)
            pain = true
        } else if isOver {
            change(.cafePursue)
            mode = 3
        }
        return drive
    }

    private mutating func fallInCafe(_ field: AirField, delta: Int) -> AirDrive {
        let isOver = plays(.hoverFall)
        _ = take(Fight.fallingShare, field: field, delta: delta)
        if isOver {
            change(.grounded)
            mode = 1
        }
        return AirDrive(frames, 7, 19, 35)
    }

    /// Links to a motion once the current one is active, and tells when it has ended.
    private mutating func plays(_ motion: AirScreamerMotion) -> Bool {
        switch step {
        case 0:
            if clock.active {
                clock.link(motion)
                step = 1
            }
        case 1:
            if clock.motion != motion || clock.active {
                step = 2
                pain = true
            }
        default: return clock.motion != motion || !clock.active
        }
        return false
    }
}
