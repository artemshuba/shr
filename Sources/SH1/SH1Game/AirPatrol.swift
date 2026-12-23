import SH1Assets

extension AirScreamer {
    // Controls 6/7, 20/21 and 35/36. During a height change each
    // pair of steps remembers whether a signal was seen in transit.
    mutating func investigate(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        let ground = kind == .standBite, glide = kind == .scratch
        let curious = control == kind.investigate
        let radius = glide ? (curious ? 12288 : 8192) : (curious ? 8192 : 6144)
        let interested = sense.visible || sense.nearby
        let signal = curious ? sense.detected : interested
        var relax = false, crossing: AirAttack?, alerted = false
        switch step {
        case 0, 1:
            if control == .glideInvestigate && step == 0 && canHover(field) {
                // Step 0 rolls for a lift, then falls through to step 1,
                // which always sets step 2 after selecting a target.
                _ = random.randomQ12(.decision)
            }
            if step == 0 || control == .glideInvestigate { timer = 24576 }
            wander(radius, around: sense.head, flying: !ground, field: field, random: &random)
            if ground {
                step = canHover(field) && random.randomQ12(.decision) < (curious ? 2048 : 1228) ? 4 : 2
            } else if glide {
                step = !curious && canHover(field) && random.randomQ12(.decision) < 409 ? 8 : 2
            } else {
                step = field.landable(positionQ12) && random.randomQ12(.decision) < (curious ? 409 : 819) ? 4 : 2
            }
        case 2, 3:
            let exit = glide ? glideExit(field) : 0
            let changeHeight = ground ? drop(field, random: &random) != 0 : (glide ? exit != 0 : landed(field))
            if changeHeight {
                step = exit == 4 ? 8 : 4
            } else if remaining < 4096 && (control != .glideWatch || timer > 0) {
                relax = step == 2 && curious && !ground
                step = control == .glideInvestigate ? 0 : 1
            } else if timer == 0 {
                relax = step == 2 && (!curious || ground)
                step = control == .glideInvestigate ? 1 : 0
            } else if sense.detected {
                step = 3
                if field.noise > 0 {
                    forwardPoint(
                        ground ? 6144 : radius, yaw: yaw + angle(sense.head) / 4,
                        flying: !ground, field: field, random: &random)
                    timer = 24576
                }
            }
        default:
            let start = step < 8 ? 4 : 8
            let destination: AirAttack = ground || start == 8 ? .hoverBite : .standBite
            switch step - start {
            case 0, 1:
                if ready(kind) {
                    let motion: AirScreamerMotion =
                        ground ? .takeOff : (glide ? (start == 8 ? .glideToHover : .land) : .steadyHover)
                    clock.link(motion)
                    crossing = destination
                    alerted = step > start
                    let latch = curious ? sense.nearby || sense.audible : interested
                    step = start + (alerted || latch ? 3 : 2)
                } else if signal {
                    step = start + 1
                }
            default:
                crossing = destination
                alerted = step == start + 3 || signal
                if alerted { step = start + 3 }
            }
        }
        let drive = steer(kind, field, speed: curious ? 1 : 0, turn: curious ? 1 : 2)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta) else { return drive }
        if let crossing {
            let next = curious && sense.visible ? crossing.evaluate : (alerted ? crossing.investigate : crossing.watch)
            if crossing == .hoverBite {
                if shape == .hovering { change(next) }
            } else if glide ? shape == .standing : standing {
                change(next)
            } else if !glide && onFloor(field) {
                clock.link(.standing)
            }
        } else if curious ? sense.visible : interested {
            change(curious ? kind.evaluate : kind.investigate)
        } else if relax && (control != .groundWatch || random.randomQ12(.decision) < 2048)
            && random.randomQ12(.decision) < (mode == 1 ? 2049 : 2867)
        {
            change(curious ? kind.watch : kind.disengage)
        }
        return drive
    }
}

extension AirScreamer {
    // Controls 15/28/43 clear the awareness bit used for surprise damage
    // and finish one frame facing ahead before the patrol begins.
    mutating func disengage(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        forwardPoint(2048, yaw: yaw, flying: kind != .standBite, field: field, random: &random)
        let drive =
            kind == .scratch
            ? steer(kind, field, speed: 1, turn: 1)
            : facePoint(kind, field, still: kind == .standBite)
        hasDetectedPlayer = false
        if !damaged(kind, field: field, multiplier: 4096, delta: delta) { change(kind.patrol) }
        return drive
    }

    // Free-roaming patrols (field_E8_0 == 0). Controls 4 and 18
    // roll for a launch when starting a leg. Control 33 selects a
    // destination and checks the landing approach in the same step.
    mutating func patrol(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        let ground = kind == .standBite, glide = kind == .scratch
        let first = step == 0
        let readyToMove = ready(kind)
        let exit = glide ? glideExit(field) : 0
        let transitionStep = glide ? 2 : 3
        var crossing: AirAttack?
        if first {
            let radius = ground ? 12288 : (glide ? 20480 : 16384)
            forwardPoint(radius + 4096, yaw: yaw, flying: !ground, field: field, random: &random)
            wander(radius, around: target, flying: !ground, field: field, random: &random)
            if glide { timer = 20480 }
            step = 1
        }
        if glide && step == 1 {
            let angle = abs(angle(target))
            if exit == 2 {
                step = 2
            } else if exit == 4 || (first && canHover(field) && movement.blocked && (remaining < 8192 || angle > 682)) {
                step = 4
            } else if first && field.landable(positionQ12) && remaining < 16384 && angle <= 341
                && random.randomQ12(.decision) < 2867
            {
                step = 2
            } else if timer == 0 || remaining < 12288 {
                step = 0
            }
        } else if !first && step < transitionStep {
            let start = step == 1
            if start {
                timer = ground ? 32768 : 24576
                step = 2
            }
            let lift = ground ? drop(field, random: &random) : (landed(field) ? 2 : 0)
            if lift != 0 {
                step = lift + 1
            } else if (remaining < 4096 && abs(angle(target)) <= 56) || movement.blocked {
                step = 0
            } else if timer == 0 {
                step = 1
            } else if start {
                if canLaunch(field, random: &random) && remaining > (ground ? 24576 : 28672) {
                    step = 5
                } else if ground {
                    if canHover(field)
                        && ((remaining < 6144 && random.randomQ12(.decision) < 2048)
                            || abs(target.y - positionQ12.y) > 4096)
                    {
                        step = 3
                    }
                } else if field.landable(positionQ12) && remaining < 12288 && random.randomQ12(.decision) < 2867 {
                    step = 3
                }
            }
        } else if step >= transitionStep {
            let offset = step - transitionStep
            let upper = offset >= 2
            if !offset.isMultiple(of: 2) || readyToMove {
                if offset.isMultiple(of: 2) {
                    let motion: AirScreamerMotion =
                        switch kind {
                        case .standBite: upper ? .launch : .takeOff
                        case .hoverBite: upper ? .hoverToGlide : .steadyHover
                        case .scratch: upper ? .glideToHover : .land
                        }
                    clock.link(motion)
                    step += 1
                }
                crossing = upper ? (glide ? .hoverBite : .scratch) : (ground ? .hoverBite : .standBite)
            }
        }
        let drive = steer(kind, field, speed: 0, turn: 1)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta) else { return drive }
        if let crossing {
            let next = sense.detected ? crossing.watch : crossing.patrol
            if crossing == .standBite {
                if glide ? shape == .standing : standing {
                    change(next)
                } else if !glide && onFloor(field) {
                    clock.link(.standing)
                }
            } else if crossing == .hoverBite ? shape == .hovering : shape == .gliding {
                change(next)
            }
        } else if sense.detected {
            change(kind.watch)
        }
        return drive
    }
}
