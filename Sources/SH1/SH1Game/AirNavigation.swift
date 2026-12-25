import SH1Assets

/// PAL BIRD controlState. The same control can run several stateStep
/// phases, including steering while a height change is still in progress.
/// Control 9 is only sampled by the perception helpers. No row of a map begins with it.
enum AirControl: Int, Sendable {
    case freeFlight = 1
    case grounded = 2
    case alertGround = 3
    case groundPatrol = 4
    case groundGuard = 5
    case groundWatch = 6
    case groundInvestigate = 7
    case groundEvaluate = 8
    case feeding = 9
    case groundPursue = 10
    case groundWithdraw = 11
    case standBite = 12
    case groundSearch = 13
    case groundEvade = 14
    case groundDisengage = 15
    case groundRecoil = 16
    case groundFall = 17
    case hoverPatrol = 18
    case hoverGuard = 19
    case hoverWatch = 20
    case hoverInvestigate = 21
    case hoverEvaluate = 22
    case hoverPursue = 23
    case hoverWithdraw = 24
    case hoverBite = 25
    case hoverSearch = 26
    case hoverEvade = 27
    case hoverDisengage = 28
    case hoverRecoil = 29
    case injuredBite = 30
    case injuredHover = 31
    case hoverFall = 32
    case glidePatrol = 33
    case glideGuard = 34
    case glideWatch = 35
    case glideInvestigate = 36
    case glideEvaluate = 37
    case glidePursue = 38
    case glideWithdraw = 39
    case scratch = 40
    case glideSearch = 41
    case glideEvade = 42
    case glideDisengage = 43
    case glideRecoil = 44
    case glideFall = 45
    /// Only the overlay of the café has these.
    case cafeAmbush = 46
    case cafePursue = 47
    case cafeWithdraw = 48
    case cafeBite = 49
    case cafeRecoil = 50
    case cafeFall = 51

    var attackGroup: AirAttack {
        switch self {
        case .alertGround, .groundPatrol, .groundGuard, .groundWatch, .groundInvestigate, .groundEvaluate,
            .feeding, .groundPursue, .groundWithdraw, .standBite, .groundSearch, .groundEvade, .groundDisengage,
            .groundRecoil,
            .groundFall:
            return .standBite
        case .hoverPatrol, .hoverGuard, .hoverWatch, .hoverInvestigate, .hoverEvaluate, .hoverPursue, .hoverWithdraw,
            .hoverBite,
            .hoverSearch, .hoverEvade, .hoverDisengage, .hoverRecoil, .injuredBite, .injuredHover, .hoverFall,
            .cafeAmbush, .cafePursue, .cafeWithdraw, .cafeBite, .cafeRecoil, .cafeFall:
            return .hoverBite
        case .glidePatrol, .glideGuard, .glideWatch, .glideInvestigate, .glideEvaluate, .glidePursue, .glideWithdraw,
            .scratch,
            .glideSearch, .glideEvade, .glideDisengage, .glideRecoil, .glideFall:
            return .scratch
        case .freeFlight, .grounded: preconditionFailure("No active pursuit group")
        }
    }
}

extension AirAttack {
    // Each route has separate ground, hover and glide entries. The PAL
    // table has gaps, so select a named entry rather than adding to an ID.
    private func route(_ ground: AirControl, _ hover: AirControl, _ glide: AirControl) -> AirControl {
        switch self {
        case .standBite: ground
        case .hoverBite: hover
        case .scratch: glide
        }
    }

    var patrol: AirControl { route(.groundPatrol, .hoverPatrol, .glidePatrol) }
    var guarding: AirControl { route(.groundGuard, .hoverGuard, .glideGuard) }
    var watch: AirControl { route(.groundWatch, .hoverWatch, .glideWatch) }
    var investigate: AirControl { route(.groundInvestigate, .hoverInvestigate, .glideInvestigate) }
    var evaluate: AirControl { route(.groundEvaluate, .hoverEvaluate, .glideEvaluate) }
    var pursue: AirControl { route(.groundPursue, .hoverPursue, .glidePursue) }
    var withdraw: AirControl { route(.groundWithdraw, .hoverWithdraw, .glideWithdraw) }
    var control: AirControl { route(.standBite, .hoverBite, .scratch) }
    var search: AirControl { route(.groundSearch, .hoverSearch, .glideSearch) }
    var evade: AirControl { route(.groundEvade, .hoverEvade, .glideEvade) }
    var disengage: AirControl { route(.groundDisengage, .hoverDisengage, .glideDisengage) }
    var fall: AirControl { route(.groundFall, .hoverFall, .glideFall) }

    /// The two ways out of each height, and the attack group that owns the new one.
    func crossing(upper: Bool) -> (motion: AirScreamerMotion, destination: AirAttack) {
        switch self {
        case .standBite: upper ? (.launch, .scratch) : (.takeOff, .hoverBite)
        case .hoverBite: upper ? (.hoverToGlide, .scratch) : (.steadyHover, .standBite)
        case .scratch: upper ? (.glideToHover, .hoverBite) : (.land, .standBite)
        }
    }
}

extension AirScreamer {
    var remaining: Int { AirField.length(target &- positionQ12) }

    mutating func wander(
        _ radius: Int, around point: Vector, flying: Bool,
        field: AirField, random: inout CombatRandom
    ) {
        let scale = (random.randomQ12(.steering) * radius) >> 12
        let heading = random.randomQ12(.steering)
        setTarget(point &+ AirField.offset(scale, heading), flying: flying, field: field, vary: true, random: &random)
    }

    mutating func forwardPoint(
        _ distance: Int, yaw direction: Int, flying: Bool,
        field: AirField, random: inout CombatRandom
    ) {
        setTarget(
            positionQ12 &+ AirField.offset(distance, direction), flying: flying,
            field: field, vary: true, random: &random)
    }

    func facePoint(_ kind: AirAttack, _ field: AirField, still: Bool = false) -> AirDrive {
        let turn = angle(target)
        if still { return AirDrive(frames, 2, 11, 30, look: turn) }
        var drive = AirDrive.approach(
            kind, clock: clock, field: field, position: positionQ12,
            yaw: yaw, outer: Int.max / 2, baseFloor: baseFloor, target: target, frames: frames)
        drive.forward.distance = 0
        return drive
    }

    // 800DC894 and 800DC6E4. These use the current alertness, the
    // distance to the remembered head and the player's current threat.
    func chances(_ kind: AirAttack, slot: Int) -> (attack: Int, retreat: Int) {
        let bias = alert ? 409 : 0
        let range = max(0, 40960 - sense.distance)
        var attack: Int =
            switch mode {
            case 3: 4096
            case 2: 2867 + bias * 2
            case 5: 819 + bias * 4
            case 0: 1638 + bias * 2
            default: range / 64 + 1638 + bias * 2
            }
        attack += (sense.threat - 4096) / 8
        if kind == .scratch && (-256..<256).contains(AimOffset.wrap(sense.bearing - yaw)) && sense.distance > 16384
            && sense.distance < 32768
        {
            attack += 819
        }
        var retreat = mode == 5 ? (range / 128 + sense.threat / 5 - bias * 2) : 0
        if healthQ12 > 300 * 4096 { retreat /= 2 }
        switch role {
        case .roaming: if slot.isMultiple(of: 2) { retreat /= 2 }
        case .guarding: retreat = slot.isMultiple(of: 2) ? 0 : retreat / 2
        case .leading: retreat = 0
        }
        return (attack, retreat)
    }

    // Controls 8/22/37. On entry the attack roll precedes any retreat
    // roll. Landing and taking off preserve the evaluation state.
    mutating func evaluate(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        let ground = kind == .standBite, glide = kind == .scratch
        let down = ground ? drop(field, random: &random) != 0 : (!glide && landed(field))
        let exit = glide ? glideExit(field) : 0
        let first = step == 0
        var go = false, still = false, switching = false
        if first {
            timer = 8192
            hasDetectedPlayer = true
        }
        switch step {
        case 0, 1:
            if glide {
                wander(16384, around: sense.head, flying: true, field: field, random: &random)
                step = 2
            } else {
                forwardPoint(sense.distance / 2, yaw: sense.bearing, flying: !ground, field: field, random: &random)
                if ground && canHover(field) && random.randomQ12(.decision) < 1228 {
                    step = 4
                } else {
                    step = random.randomQ12(.decision) < (alert ? 1637 : 819) ? 2 : 3
                }
            }
        case 2:
            go = true
            if glide && exit != 0 {
                step = exit == 2 ? 3 : 5
            } else if !glide && down {
                step = 4
            } else if timer == 0 {
                step = 0
            } else if remaining < 4096 {
                step = 1
            }
        case 3 where !glide:
            forwardPoint(sense.distance / 2, yaw: sense.bearing, flying: !ground, field: field, random: &random)
            if down {
                step = 4
            } else if timer == 0 {
                step = 0
            } else {
                still = ground && (-113..<113).contains(AimOffset.wrap(sense.bearing - yaw))
            }
        default:
            if glide { step -= 1 }
            switching = !step.isMultiple(of: 2) || ready(kind)
            let current = control
            transition(
                kind, upper: glide && step > 2, field: field, ground: .groundEvaluate, hover: .hoverEvaluate,
                glide: .glideEvaluate)
            if glide && current == control { step += 1 }
        }
        let drive = glide || go ? steer(kind, field) : facePoint(kind, field, still: still)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta) else { return drive }
        if first {
            let odds = chances(kind, slot: random.actor ?? 0)
            if random.randomQ12(.decision) < odds.attack {
                if role.isLeader { callHelp(Self.attackHelp, random: &random) }
                change(kind.pursue)
                voice.call()
            } else if random.randomQ12(.decision) < odds.retreat {
                change(kind.evade)
                voice.call()
            }
        } else if !switching && !sense.visible {
            change(kind.investigate)
        }
        return drive
    }

    // Controls 14/27/42. When all available escape points are closer
    // to the player than the current position, the enemy attacks instead.
    mutating func evade(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        let ground = kind == .standBite, glide = kind == .scratch
        let down = !ground && !glide && landed(field)
        let exit = glide ? glideExit(field) : 0
        let distance = sense.distance
        // The airborne controllers compare the distance captured before
        // a step-one reroute. Only control 14 rereads it after steering.
        let previousRange = !ground && step == 1 ? remaining : nil
        var closer = false, switching = false
        switch step {
        case 0:
            closer = retreatPoint(field, random: &random)
            let relative = AimOffset.wrap(sense.bearing - yaw)
            let launch = abs(relative) > 1365 || (distance < 20480 && abs(relative) > 682)
            if !glide && canLaunch(field, random: &random) && (ground || movement.forward > 6144) && launch {
                step = 4
            } else if ground && canHover(field) && (distance < 8192 || random.randomQ12(.decision) < 1638) {
                step = 2
            } else if glide && canHover(field) && (-341..<341).contains(relative) {
                step = 4
            } else {
                timer = 8192
                step = 1
            }
        case 1:
            let lift = ground ? drop(field, random: &random) : exit
            if lift != 0 {
                step = lift
            } else if down {
                step = 2
            } else if remaining < 8192 || movement.blocked {
                closer = retreatPoint(field, random: &random)
            } else if timer == 0 {
                step = 0
            }
        default:
            switching = !step.isMultiple(of: 2) || ready(kind)
            transition(
                kind, upper: step >= 4, field: field, ground: .groundEvade, hover: .hoverEvade, glide: .glideEvade)
        }
        let drive = steer(kind, field, fast: true)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta), !switching else { return drive }
        let range = previousRange ?? remaining
        if closer || (((sense.visible && distance < 61440) || distance < 16384) && range < 6144) {
            change(kind.pursue)
            mode = 3
            voice.call()
        } else if distance > 122880 && range < 4096 {
            change(kind.investigate)
        }
        return drive
    }
}
