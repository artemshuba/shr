import SH1Assets

extension AirScreamer {
    // The beak points at a position near the player. A gliding attacker
    // leads the player's velocity and checks time to contact instead.
    mutating func aim(_ kind: AirAttack, field: AirField, delta: Int, random: inout CombatRandom) -> Int {
        var time = 0
        switch kind {
        case .standBite:
            if control == .standBite { return 0 }
            target = field.groundTarget(from: positionQ12)
        case .hoverBite:
            target = field.hoverTarget(from: positionQ12, yaw: yaw, radius: hull.outer, baseFloor: baseFloor)
        case .scratch:
            (target, time) = field.lead(
                from: positionQ12, own: cylinder, yaw: yaw, forward: movement.forward, delta: delta,
                baseFloor: baseFloor)
        }
        waypoint = route(field).toward(target, random: &random).position
        return time
    }

    func canHover(_ field: AirField) -> Bool {
        let surface = field.ground(positionQ12)
        return [0, 7, 12].contains(surface.material)
            || surface.height + hull.top * 2 >= field.ceilings.query(positionQ12).height
    }

    /// In the dark nobody glides, except a Night Flutter on Hard.
    private func glides(in field: AirField) -> Bool {
        field.light != .dark || (species == .nightFlutter && field.difficulty == .hard)
    }

    func canLaunch(_ field: AirField, random: inout CombatRandom) -> Bool {
        guard glides(in: field) else { return false }

        let ahead = positionQ12 &+ AirField.offset(8192, yaw) &+ [0, 2048, 0]
        return route(field).probe(ahead, save: false, random: &random).clear
    }

    func drop(_ field: AirField, random: inout CombatRandom) -> Int {
        guard standing, positionQ12.y < field.floor(positionQ12) - 2867 else { return 0 }
        if canLaunch(field, random: &random) && movement.forward > 6144 { return 4 }
        return field.ceilings.query(positionQ12).height < positionQ12.y + hull.top - 8192 ? 2 : 0
    }

    private func lowPass(_ field: AirField, distance: Int) -> Bool {
        let hit = field.ceilings.query(positionQ12, waypoint &- positionQ12)
        guard hit.distance <= distance, field.floor(positionQ12) + hull.top >= hit.height else { return false }
        let y = waypoint.y < positionQ12.y ? positionQ12.y : waypoint.y
        return y + hull.top < hit.height
    }

    func onFloor(_ field: AirField) -> Bool { positionQ12.y > field.floor(positionQ12) - 819 }

    func landed(_ field: AirField) -> Bool {
        clock.active && (clock.motion == .hover || clock.motion == .steadyHover) && field.landable(positionQ12)
            && ((movement.fall >= 0 && onFloor(field)) || lowPass(field, distance: 4096))
    }

    func glideExit(_ field: AirField) -> Int {
        guard gliding else { return 0 }
        if movement.stoppedGlide || !glides(in: field) { return 4 }
        guard field.landable(positionQ12), onFloor(field) || lowPass(field, distance: 8192) else { return 0 }
        let ahead = positionQ12 &+ AirField.offset(movement.forward, yaw)
        return !field.landable(ahead) || field.floor(ahead) + 4915 > positionQ12.y ? 4 : 2
    }

    func ready(_ kind: AirAttack) -> Bool {
        switch kind {
        case .standBite: standing
        case .hoverBite: hovering
        case .scratch: gliding
        }
    }

    func steer(
        _ kind: AirAttack, _ field: AirField, fast: Bool = false,
        retreat: Bool = false, speed: Int = 2, turn: Int = 0
    ) -> AirDrive {
        AirDrive.approach(
            kind, clock: clock, field: field, position: positionQ12, yaw: yaw, outer: hull.outer,
            baseFloor: baseFloor, target: retreat ? target : waypoint, frames: frames,
            fast: fast, retreat: retreat, speed: speed, turn: turn)
    }

    mutating func transition(
        _ kind: AirAttack, upper: Bool, field: AirField, ground: AirControl,
        hover: AirControl, glide: AirControl
    ) {
        let motion = kind.crossing(upper: upper).motion
        if step.isMultiple(of: 2) {
            guard ready(kind) else { return }
            clock.link(motion)
            step += 1
        }
        switch motion {
        case .takeOff, .glideToHover:
            if shape == .hovering { change(hover) }
        case .launch, .hoverToGlide:
            if shape == .gliding { change(glide) }
        case .steadyHover:
            if standing { change(ground) } else if onFloor(field) { clock.link(.standing) }
        case .land:
            if shape == .standing { change(ground) }
        default: break
        }
    }

    // Controls 10, 23 and 38. Step one checks the attack envelope
    // before applying this frame's velocity and reaction to damage.
    mutating func pursue(_ kind: AirAttack, field: AirField, delta: Int, random: inout CombatRandom) -> AirDrive {
        let down = kind == .hoverBite && landed(field)
        let exit = kind == .scratch ? glideExit(field) : 0
        let lead = aim(kind, field: field, delta: delta, random: &random)
        let range = AirField.length(target &- positionQ12)
        let turn = angle(target), rise = target.y - positionQ12.y
        var attackNow = false, turnAway = false
        let incoming = step
        switch incoming {
        case 0:
            let distance = sense.distance + random.randomQ12(.decision) * 4
            if kind != .scratch && canLaunch(field, random: &random) && distance > 32768 {
                step = 4
            } else if kind == .standBite {
                step = !canHover(field) || (distance <= 16384 && random.randomQ12(.decision) >= 2048) ? 1 : 2
            } else if kind == .hoverBite {
                let yawDelta = AimOffset.wrap(field.yaw - yaw)
                step =
                    !field.landable(positionQ12) || distance >= 16384 || !(-341..<341).contains(yawDelta)
                        || random.randomQ12(.decision) >= 819 ? 1 : 2
            } else {
                step = !canHover(field) || distance >= 12288 || random.randomQ12(.decision) >= 819 ? 1 : 4
            }
            timer = 16384
        case 1:
            switch kind {
            case .standBite:
                let lift = drop(field, random: &random)
                let head = positionQ12.y + hull.top + 409 - field.player.y
                if lift != 0 {
                    step = lift
                } else if range < 4505 {
                    if canHover(field) && !(-6553...0).contains(head) {
                        step = 2
                    } else {
                        attackNow = range < 2457 && (-256..<256).contains(turn)
                    }
                } else if timer == 0 {
                    step = 0
                }
            case .hoverBite:
                if down {
                    step = 2
                } else if rise > -819 && rise < 3276 && range < hull.outer + 614 && (-256..<256).contains(turn) {
                    attackNow = true
                } else if timer == 0 {
                    step = 0
                }
            case .scratch:
                if exit != 0 {
                    step = exit
                } else if abs(rise) <= 819 && lead > 1433 && lead < 2253 && abs(turn) <= 128 {
                    attackNow = true
                } else if abs(turn) > 1024 && range < 16384 {
                    turnAway = true
                } else if timer == 0 {
                    step = 0
                }
            }
        default:
            transition(
                kind, upper: step >= 4, field: field, ground: .groundPursue, hover: .hoverPursue, glide: .glidePursue)
        }
        let drive = steer(kind, field, fast: true)
        if attackNow {
            if field.canAttack {
                if ready(kind) { change(kind.control) }
            } else if kind != .scratch {
                change(kind.withdraw)
            }
        } else if incoming <= 1 {
            if role.isTooFar(positionQ12) {
                change(kind.evade)
            } else if !sense.visible {
                change(kind.search)
            } else if turnAway {
                change(.glideWithdraw)
            }
        }
        return drive
    }
}

extension AirScreamer {
    mutating func setTarget(
        _ point: Vector, flying: Bool, field: AirField,
        vary: Bool = false, random: inout CombatRandom
    ) {
        target = point
        target.y = field.floor(point)
        if flying {
            let altitude = vary ? 6144 + random.randomQ12(.steering) / 2 : 6963
            target.y = max(field.lowerLimit, min(baseFloor, target.y) - altitude)
        }
        waypoint = route(field).toward(target, random: &random).position
    }

    // sharedFunc_800DE250 searches 16 headings. Control 39 consumes
    // this search even though the next target overwrites its result.
    @discardableResult
    mutating func retreatPoint(_ field: AirField, random: inout CombatRandom) -> Bool {
        let start = AirField.angle(positionQ12 &- sense.head)
        let radius = random.randomQ12(.steering) * 4 + 16384
        let stride = random.randomQ12(.steering) < 2048 ? 256 : -256
        var best = -1, closer = false
        let flying = shape != .standing
        for i in 0..<16 {
            let delta = i * stride
            // The unsigned 300° window in 800DE250 rejects both edges
            // of the rear arc. Exactly 13 headings consume altitude rolls.
            guard (0..<3413).contains(AimOffset.wrap(delta) + 1706) else { continue }
            var p = positionQ12 &+ AirField.offset(radius, start + delta)
            if flying {
                let height = min(field.floor(p), baseFloor) - 6144 - random.randomQ12(.steering) / 2
                p.y = max(field.lowerLimit, height)
            }
            p = route(field).probe(p, save: true, random: &random).position
            let distance = AirField.length(p &- sense.head)
            let score = distance + 2 * AirField.length(p &- positionQ12)
            if score > best {
                best = score + 409
                closer = distance < AirField.length(positionQ12 &- sense.head)
                target = p
            }
        }
        if !flying { target.y = field.floor(target) }
        waypoint = route(field).toward(target, random: &random).position
        return closer
    }

    mutating func withdraw(_ kind: AirAttack, field: AirField, random: inout CombatRandom) -> AirDrive {
        if kind == .scratch { return glideAway(field, random: &random) }

        let ground = kind == .standBite
        var forward = false, switching = false
        switch step {
        case 0: forward = beginWithdrawal(ground: ground, field: field, random: &random)
        case 1:
            if ground ? drop(field, random: &random) != 0 : landed(field) { step = 2 }
        case 2, 3:
            switching = step == 3 || ready(kind)
            transition(
                kind, upper: false, field: field, ground: sense.visible ? .groundWithdraw : .groundSearch,
                hover: sense.visible ? .hoverWithdraw : .hoverSearch, glide: .glideWithdraw)
        case 4:
            forward = true
            if !ground && landed(field) {
                step = 2
            } else if movement.forward > 6144 {
                step = 5
            } else if AirField.length(target &- positionQ12) < 12288 || timer == 0 {
                step = 1
            }
        default:
            if step == 5 && hovering {
                clock.link(.hoverToGlide)
                step = 6
            }
            forward = step == 6
            if forward && shape == .gliding { change(.glideWithdraw) }
        }

        if !forward {
            setTarget(sense.head, flying: !ground, field: field, random: &random)
            if !switching && (timer == 0 || sense.distance > 8192) {
                change(sense.visible ? kind.pursue : kind.search)
            }
        }

        return steer(kind, field, retreat: !forward)
    }

    private mutating func glideAway(_ field: AirField, random: inout CombatRandom) -> AirDrive {
        var expired = false
        switch step {
        case 0: aimRetreat(field, random: &random)
        case 1:
            let exit = glideExit(field)
            if exit != 0 {
                step = exit
            } else {
                expired = remaining < 8192 || abs(angle(target)) > 1024 || timer == 0
            }
        default:
            transition(
                .scratch, upper: step >= 4, field: field, ground: .groundSearch, hover: .hoverSearch,
                glide: .glideWithdraw)
            return steer(.scratch, field)
        }

        if sense.visible && sense.distance > 28672 {
            change(.glidePursue)
        } else if expired {
            if mode != 3 { mode = 2 }
            change(.glideSearch)
        }

        return steer(.scratch, field)
    }

    private mutating func aimRetreat(_ field: AirField, random: inout CombatRandom) {
        retreatPoint(field, random: &random)
        let d = sense.distance
        let radius = (d > 24576 ? 24576 : min(49152 - d, 40960)) + random.randomQ12(.steering) * 2
        let away = AimOffset.wrap(sense.bearing - yaw + 2048) / 2
        let heading = yaw + away + (random.randomQ12(.steering) - 2048) / 8
        setTarget(
            positionQ12 &+ AirField.offset(radius, heading), flying: true, field: field, vary: true, random: &random)
        timer = 20480
        step = 1
    }

    /// Returns true when a hovering actor flies straight ahead instead of backing away.
    private mutating func beginWithdrawal(ground: Bool, field: AirField, random: inout CombatRandom) -> Bool {
        if ground {
            if canHover(field) && random.randomQ12(.decision) < 2867 {
                step = 2
            } else {
                timer = 8192
                step = 1
            }
            return false
        }

        timer = 8192
        guard random.randomQ12(.decision) < 2867 else {
            step = 1
            return false
        }

        setTarget(
            positionQ12 &+ AirField.offset(32768, yaw), flying: true, field: field, vary: true, random: &random)
        step = 4
        return true
    }

    // Controls 13, 26, 41 search the last observed head after losing sight.
    mutating func search(_ kind: AirAttack, field: AirField, random: inout CombatRandom) -> AirDrive {
        let ground = kind == .standBite
        let flying = kind == .scratch
        var switching = false, fallback: AirControl?
        if step == 0 { setTarget(sense.head, flying: !ground, field: field, random: &random) }
        switch step {
        case 0, 1:
            timer = 16384
            step = ground && canHover(field) && random.randomQ12(.decision) < 1638 ? 3 : 2
        case 2:
            let range = AirField.length(target &- positionQ12)
            if flying {
                let exit = glideExit(field)
                if exit != 0 {
                    step = exit == 2 ? 3 : 5
                } else if range < 2048 {
                    if canHover(field) && random.randomQ12(.decision) < 1228 {
                        step = 5
                    } else {
                        fallback = .glideInvestigate
                    }
                } else if range < 16384 && abs(angle(target)) > 1024 {
                    fallback = .glideWithdraw
                }
                if timer == 0 {
                    wander(10240, around: sense.head, flying: true, field: field, random: &random)
                    step = 1
                }
            } else if ground ? drop(field, random: &random) != 0 : landed(field) {
                step = 3
            } else if range < 2048 || timer == 0 {
                wander(ground ? 8192 : 10240, around: sense.head, flying: !ground, field: field, random: &random)
                if range >= 2048 { step = 1 }
            }
        default:
            let upper = step > 4
            switching = step.isMultiple(of: 2) || ready(kind)
            if switching {
                let current = control
                step -= 1
                transition(
                    kind, upper: upper, field: field, ground: sense.visible ? .groundPursue : .groundSearch,
                    hover: sense.visible ? .hoverPursue : .hoverSearch, glide: .glidePursue)
                if current == control { step += 1 }
            }
        }
        if !switching {
            if role.isTooFar(positionQ12) {
                change(kind.evade)
            } else if sense.visible {
                change(kind.pursue)
            } else if let fallback {
                change(fallback)
            } else if !flying && timer == 0 && !sense.nearby && random.randomQ12(.decision) < 2048 {
                change(ground ? .groundInvestigate : .hoverInvestigate)
            }
        }
        return steer(kind, field, speed: 1)
    }
}
