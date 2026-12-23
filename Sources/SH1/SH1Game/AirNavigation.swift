import SH1Assets

extension AirAttack {
    // Corresponding outdoor controls in the ground, hover and glide groups.
    var watch: Int { self == .standBite ? 6 : (self == .hoverBite ? 20 : 35) }
    var investigate: Int { watch + 1 }
    var evaluate: Int { watch + 2 }
    var evade: Int { control + 2 }
    var disengage: Int { control + 3 }
    var patrol: Int { self == .standBite ? 4 : (self == .hoverBite ? 18 : 33) }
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
        if slot.isMultiple(of: 2) { retreat /= 2 }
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
            transition(kind, upper: glide && step > 2, field: field, ground: 8, hover: 22, glide: 37)
            if glide && current == control { step += 1 }
        }
        let drive = glide || go ? steer(kind, field) : facePoint(kind, field, still: still)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta) else { return drive }
        if first {
            let odds = chances(kind, slot: random.actor ?? 0)
            if random.randomQ12(.decision) < odds.attack {
                change(kind.control - 2)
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
            transition(kind, upper: step >= 4, field: field, ground: 14, hover: 27, glide: 42)
        }
        let drive = steer(kind, field, fast: true)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta), !switching else { return drive }
        let range = previousRange ?? remaining
        if closer || (((sense.visible && distance < 61440) || distance < 16384) && range < 6144) {
            change(kind.control - 2)
            mode = 3
            voice.call()
        } else if distance > 122880 && range < 4096 {
            change(kind.investigate)
        }
        return drive
    }
}
