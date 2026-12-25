import SH1Assets

extension AirScreamer {
    // Controls 6/7, 20/21 and 35/36. During a height change each
    // pair of steps remembers whether a signal was seen in transit.
    mutating func investigate(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        let curious = control == kind.investigate
        let interested = sense.visible || sense.nearby
        var relax = false
        var crossing: (destination: AirAttack, alerted: Bool)?
        switch step {
        case 0, 1: beginInvestigation(kind, curious: curious, field: field, random: &random)
        case 2, 3: relax = continueInvestigation(kind, curious: curious, field: field, random: &random)
        default: crossing = crossWhileInvestigating(kind, curious: curious)
        }

        let drive = steer(kind, field, speed: curious ? 1 : 0, turn: curious ? 1 : 2)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta) else { return drive }

        if let (destination, alerted) = crossing {
            let next = alerted ? destination.investigate : destination.watch
            finishCrossing(
                from: kind, to: destination, next: curious && sense.visible ? destination.evaluate : next, field: field)
        } else if curious ? sense.visible : interested {
            change(curious ? kind.evaluate : kind.investigate)
        } else if relax && (control != .groundWatch || random.randomQ12(.decision) < 2048)
            && random.randomQ12(.decision) < (mode == 1 ? 2049 : 2867)
        {
            change(curious ? kind.watch : kind.disengage)
        }

        return drive
    }

    private func searchRadius(_ kind: AirAttack, curious: Bool) -> Int {
        kind == .scratch ? (curious ? 12288 : 8192) : (curious ? 8192 : 6144)
    }

    private mutating func beginInvestigation(
        _ kind: AirAttack, curious: Bool, field: AirField, random: inout CombatRandom
    ) {
        if control == .glideInvestigate && step == 0 && canHover(field) {
            // Step 0 rolls for a lift, then falls through to step 1,
            // which always sets step 2 after selecting a target.
            _ = random.randomQ12(.decision)
        }
        if step == 0 || control == .glideInvestigate { timer = 24576 }
        wander(
            searchRadius(kind, curious: curious), around: sense.head, flying: kind != .standBite,
            field: field, random: &random)

        switch kind {
        case .standBite:
            step = canHover(field) && random.randomQ12(.decision) < (curious ? 2048 : 1228) ? 4 : 2
        case .hoverBite:
            step = field.landable(positionQ12) && random.randomQ12(.decision) < (curious ? 409 : 819) ? 4 : 2
        case .scratch:
            step = !curious && canHover(field) && random.randomQ12(.decision) < 409 ? 8 : 2
        }
    }

    /// Returns true when the leg ended without a reason to stay alert.
    private mutating func continueInvestigation(
        _ kind: AirAttack, curious: Bool, field: AirField, random: inout CombatRandom
    ) -> Bool {
        let ground = kind == .standBite, glide = kind == .scratch
        let exit = glide ? glideExit(field) : 0
        let changeHeight = ground ? drop(field, random: &random) != 0 : (glide ? exit != 0 : landed(field))
        if changeHeight {
            step = exit == 4 ? 8 : 4
        } else if remaining < 4096 && (control != .glideWatch || timer > 0) {
            let relax = step == 2 && curious && !ground
            step = control == .glideInvestigate ? 0 : 1
            return relax
        } else if timer == 0 {
            let relax = step == 2 && (!curious || ground)
            step = control == .glideInvestigate ? 1 : 0
            return relax
        } else if sense.detected {
            step = 3
            if field.noise > 0 {
                forwardPoint(
                    ground ? 6144 : searchRadius(kind, curious: curious), yaw: yaw + angle(sense.head) / 4,
                    flying: !ground, field: field, random: &random)
                timer = 24576
            }
        }

        return false
    }

    /// Steps 4–7 use the lower height change, 8–11 the upper one.
    private mutating func crossWhileInvestigating(
        _ kind: AirAttack, curious: Bool
    ) -> (destination: AirAttack, alerted: Bool)? {
        let start = step < 8 ? 4 : 8
        let (motion, destination) = kind.crossing(upper: start == 8)
        let interested = sense.visible || sense.nearby
        let signal = curious ? sense.detected : interested
        guard step - start < 2 else {
            let alerted = step == start + 3 || signal
            if alerted { step = start + 3 }
            return (destination, alerted)
        }

        guard ready(kind) else {
            if signal { step = start + 1 }
            return nil
        }

        clock.link(motion)
        let alerted = step > start
        let latch = curious ? sense.nearby || sense.audible : interested
        step = start + (alerted || latch ? 3 : 2)
        return (destination, alerted)
    }

    /// Enter the next control once the body has the shape of the new
    /// height. A hovering actor on the floor still has to stand up.
    private mutating func finishCrossing(
        from kind: AirAttack, to destination: AirAttack, next: AirControl, field: AirField
    ) {
        let glide = kind == .scratch
        let arrived =
            switch destination {
            case .standBite: glide ? shape == .standing : standing
            case .hoverBite: shape == .hovering
            case .scratch: shape == .gliding
            }
        if arrived {
            change(next)
        } else if destination == .standBite && !glide && onFloor(field) {
            clock.link(.standing)
        }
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
        if !damaged(kind, field: field, multiplier: 4096, delta: delta) { change(rest(kind)) }
        return drive
    }

    // Patrols of roaming birds and of guards. Controls 4 and 18
    // roll for a launch when starting a leg. Control 33 selects a
    // destination and checks the landing approach in the same step.
    mutating func patrol(
        _ kind: AirAttack, field: AirField, delta: Int,
        random: inout CombatRandom
    ) -> AirDrive {
        let glide = kind == .scratch
        let first = step == 0
        // The landing approach still aims at the previous waypoint.
        let exit = glide ? glideExit(field) : 0
        let crossingStep = glide ? 2 : 3
        let arrival = AirArrival(rawValue: step)
        if first {
            if let post = role.post {
                beginGuarding(kind, post: post, field: field, random: &random)
            } else {
                beginPatrol(kind, field: field, random: &random)
            }
        }

        var destination: AirAttack?
        if let arrival {
            arrive(arrival, kind, field: field, random: &random)
        } else if glide && step == 1 {
            glideLeg(first: first, exit: exit, field: field, random: &random)
        } else if step >= crossingStep {
            destination = crossWhilePatrolling(kind, from: crossingStep)
        } else if !first && role.post != nil {
            guardLeg(kind, field: field, random: &random)
        } else if !first {
            patrolLeg(kind, field: field, random: &random)
        }

        let drive = steer(kind, field, speed: 0, turn: 1)
        guard !damaged(kind, field: field, multiplier: 4096, delta: delta) else { return drive }

        if let destination {
            let next = sense.detected ? destination.watch : rest(destination)
            finishCrossing(from: kind, to: destination, next: next, field: field)
        } else if sense.detected {
            change(kind.watch)
        }

        return drive
    }

    /// The control of a bird that has nothing to do.
    private func rest(_ kind: AirAttack) -> AirControl { role.post == nil ? kind.patrol : kind.guarding }

    private mutating func beginPatrol(_ kind: AirAttack, field: AirField, random: inout CombatRandom) {
        let flying = kind != .standBite
        let radius =
            switch kind {
            case .standBite: 12288
            case .hoverBite: 16384
            case .scratch: 20480
            }
        forwardPoint(radius + 4096, yaw: yaw, flying: flying, field: field, random: &random)
        wander(radius, around: target, flying: flying, field: field, random: &random)
        if kind == .scratch { timer = 20480 }
        step = 1
    }

    private mutating func glideLeg(first: Bool, exit: Int, field: AirField, random: inout CombatRandom) {
        let angle = abs(angle(target))
        if exit == 2 {
            step = 2
        } else if exit == 4 || (first && canHover(field) && movement.blocked && (remaining < 8192 || angle > 682)) {
            step = 4
        } else if first && field.landable(positionQ12) && remaining < 16384 && angle <= 341
            && random.randomQ12(.decision) < 2867
        {
            step = 2
        } else if timer == 0 || remaining < (role.post == nil ? 12288 : 8192) {
            step = 0
        }
    }

    private mutating func patrolLeg(_ kind: AirAttack, field: AirField, random: inout CombatRandom) {
        let ground = kind == .standBite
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
    }

    /// Even offsets wait for the pose that can start the height change.
    private mutating func crossWhilePatrolling(_ kind: AirAttack, from start: Int) -> AirAttack? {
        let offset = step - start
        var (motion, destination) = kind.crossing(upper: offset >= 2)
        // Control 19 takes the motion that starts from the ground.
        if kind == .hoverBite && role.post != nil && destination == .scratch { motion = .launch }

        if offset.isMultiple(of: 2) {
            guard ready(kind) else { return nil }

            clock.link(motion)
            step += 1
        }

        return destination
    }
}
