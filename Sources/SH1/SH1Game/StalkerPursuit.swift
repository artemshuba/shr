import SH1Assets

/// Stalker controls 3, 4 and the steps of 5. Rolls with a fixed chance per
/// update and the choice of an attack wait for the PAL poll. Everything
/// else scales with the step.
extension StalkerControl {
    typealias Vector = SIMD3<Int>

    /// It forgets Harry this long after it lost him, 1.2 s.
    private static let memory = 4915
    /// Length of a way around a wall, 2.5 m.
    private static let detour = 10240
    /// Below this distance it is too close for either attack, 0.7 m.
    private static let tooClose = 2867
    /// Speeds in Q12 metres a second, 0.7 and 0.35.
    private static let walkSpeed = 2867, strollSpeed = 1433
    /// Q12 accelerations: 0.5 on foot, 1 during a swipe, 6 to stand still.
    private static let walkGain = 2048, stepGain = 4096, brake = 24576

    /// `hidden` answers whether the street hides Harry, `onScreen` whether
    /// the camera sees the Stalker. Both are asked only when it matters.
    mutating func pursue(
        _ view: StalkerView, from p: Vector, probe: some PursuitProbe, random: inout CombatRandom,
        hidden: () -> Bool, onScreen: () -> Bool, cry: (Cry, inout CombatRandom) -> Void
    ) {
        switch state {
        case .haunt: haunt(view, from: p, probe: probe, random: &random, onScreen: onScreen, cry: cry)
        case .chase: chase(view, from: p, probe: probe, random: &random, hidden: hidden, onScreen: onScreen, cry: cry)
        case .wander: wander(view, from: p, probe: probe, random: &random, hidden: hidden, cry: cry)
        case .swipe: swipe(view, from: p)
        case .grab, .stagger, .rise, .down, .dead: break
        }
    }

    private func sees(_ view: StalkerView, from p: Vector, sight: EnemySight, hidden: () -> Bool) -> Bool {
        sight.covers(EnemyBearing(view.point &- p, yaw: yaw)) && !hidden()
    }

    /// One pass towards what is left of the turn. A remainder within the
    /// threshold stays, the original never snaps to the exact heading.
    mutating func steer(rate: Int, threshold: Int, turn: Int) {
        if abs(turn) > threshold { yaw += turn > 0 ? rate : -rate }
    }

    private mutating func forget(_ delta: Int, chance: Int, poll: Bool, random: inout CombatRandom) {
        unseen += delta
        let lapse = poll && random.rand16(.decision) % chance == 0
        if lapse || unseen > Self.memory {
            unseen = 0
            aware = false
        }
    }
}

// MARK: - Chase

extension StalkerControl {
    // Stalker_Control_3
    private mutating func chase(
        _ view: StalkerView, from p: Vector, probe: some PursuitProbe, random: inout CombatRandom,
        hidden: () -> Bool, onScreen: () -> Bool, cry: (Cry, inout CombatRandom) -> Void
    ) {
        let senses = StalkerSenses(view.light, short: shortSighted)
        let goal = view.spot &+ view.lead
        let bearing = EnemyBearing([goal.x - p.x, 0, goal.y - p.z], yaw: yaw)

        // At the very point it runs for, it listens for Harry himself.
        let range = bearing.distance == 0 ? EnemyBearing(view.point &- p, yaw: yaw).distance : bearing.distance
        if sees(view, from: p, sight: senses.chasing, hidden: hidden)
            || StalkerSenses.hears(view.noise, at: range, keenness: 4096)
        {
            target = goal
            unseen = 0
            if !aware {
                aware = true
                cry(.notice, &random)
            }
        } else if aware {
            forget(view.step.delta, chance: 512, poll: view.step.control > 0, random: &random)
        }

        // More than 8 m away.
        if bearing.distance > 32768 && hostile && aware && !onScreen() { snapping = true }

        let way = SIMD2(view.point.x - p.x, view.point.z - p.z)
        if clock.playback.motion == .walk && clock.playback.active && !falling && !probe.wall(before: way) {
            approach(view, from: p, goal: goal, bearing: bearing, near: senses.near, random: &random, cry: cry)
        } else {
            goAround(view, from: p, probe: probe, random: &random)
        }

        // Harry is far off and the last known spot turned out empty.
        if clock.playback.motion == .walk && clock.playback.active && senses.far * 2 < bearing.distance
            && EnemyBearing([p.x - target.x, 0, p.z - target.y], yaw: yaw).distance < senses.near >> 1
        {
            state = .wander
        }
    }

    /// Straight at Harry, faster the better it faces him.
    private mutating func approach(
        _ view: StalkerView, from p: Vector, goal: SIMD2<Int>, bearing: EnemyBearing, near: Int,
        random: inout CombatRandom, cry: (Cry, inout CombatRandom) -> Void
    ) {
        let delta = view.step.delta
        var turn = bearing.turn
        wait = 0
        walk(at: (2048 - abs(turn)) * 2, by: Self.walkGain, delta: delta)

        if snapping {
            yaw = CombatAngles.angle(target.x - p.x, target.y - p.z)
        } else {
            // Up to four passes at 90 degrees a second each when Harry is
            // close, a single one otherwise.
            let threshold = (delta >> 3) + 1
            for _ in 0..<(abs(turn) > 1024 ? 4 : 3) {
                steer(rate: delta >> 2, threshold: threshold, turn: turn)
                turn = GroanerMovement.signed(bearing.heading - yaw)
                if abs(turn) < threshold || bearing.distance > near >> 2 { break }
            }
        }

        if view.step.control > 0 {
            strike(view, from: p, distance: bearing.distance, turn: turn, random: &random, cry: cry)
        }
    }

    /// Choose between a swipe, a grab and a step back.
    private mutating func strike(
        _ view: StalkerView, from p: Vector, distance: Int, turn: Int, random: inout CombatRandom,
        cry: (Cry, inout CombatRandom) -> Void
    ) {
        // No grab while Harry is held or stands 0.3 m higher or lower. A hit
        // that interrupted its own hold leaves the mark behind.
        let swipes: Bool
        if view.held || grabbing || abs(p.y - view.point.y) > 1228 {
            swipes = true
        } else {
            swipes = (random.rand16(.decision) & 3 != 0) == prefersSwipe
        }
        let open = view.alive && !view.protected

        if swipes {
            // Within 0.9 m and 90 degrees, rarely from too close.
            if !view.protected && distance < 3686
                && (distance > Self.tooClose || random.rand16(.decision) & 3 == 0)
                && abs(turn) < 1024 && view.alive
            {
                beginSwipe()
                cry(.attack, &random)
                return
            }
        } else if open && distance < 4096 && distance > 2048 && abs(turn) < 682 {
            // Between 0.5 m and 1 m, within 60 degrees.
            beginGrab(player: view.yaw)
            return
        }

        if distance < Self.tooClose { state = .wander }
    }

    mutating func beginSwipe() {
        state = .swipe
        attacking = true
        let key = clock.playback.frame
        if (493...504).contains(key) {
            // Finish the stride first.
            clock.redirect(.finishStride)
            clock.origin = StalkerClock.afterStride
            clock.entry = 0
            return
        }

        clock.link(.swipe)
        clock.origin = key - 477
        clock.entry =
            switch key {
            case 478...481: 1
            case 482...487: 2
            case 488...490: 3
            case 491...492: 4
            default: 0
            }
    }

    mutating func beginGrab(player: Int) {
        state = .grab
        attacking = true
        grabbing = true
        grab = StalkerGrab()
        let facing = abs(GroanerMovement.signed(player - yaw)) > 1024
        clock.link(facing ? .grabFront : .grabBehind)
        clock.origin = clock.playback.frame - 477
    }

    /// Follow a free way for about three seconds, then look for another.
    private mutating func goAround(
        _ view: StalkerView, from p: Vector, probe: some PursuitProbe, random: inout CombatRandom
    ) {
        let delta = view.step.delta
        walk(at: Self.walkSpeed, by: Self.walkGain, delta: delta)

        if wait == 0 {
            let way = SIMD2(target.x - p.x, target.y - p.z)
            heading =
                probe.heading(toward: way, distance: Self.detour, approach: true, random: &random) ?? yaw - 2048
        }
        wait += delta
        if wait > 12288 && view.step.control > 0 && random.rand16(.decision) & 15 == 0 { wait = 0 }

        if snapping {
            yaw = heading
        } else {
            steer(
                rate: delta >> 2, threshold: (delta >> 3) + 1, turn: GroanerMovement.signed(heading - yaw))
        }
    }
}

// MARK: - Wander

extension StalkerControl {
    // Stalker_Control_4
    private mutating func wander(
        _ view: StalkerView, from p: Vector, probe: some PursuitProbe, random: inout CombatRandom,
        hidden: () -> Bool, cry: (Cry, inout CombatRandom) -> Void
    ) {
        let delta = view.step.delta, poll = view.step.control > 0
        let senses = StalkerSenses(view.light, short: shortSighted)
        let distance = EnemyBearing(view.point &- p, yaw: yaw).distance
        let notices =
            sees(view, from: p, sight: senses.wandering, hidden: hidden)
            || StalkerSenses.hears(view.noise, at: distance, keenness: 3276)

        walk(at: strolling ? Self.strollSpeed : Self.walkSpeed, by: Self.walkGain, delta: delta)
        roam(delta: delta, poll: poll, from: p, probe: probe, random: &random)
        if strolling {
            stroll(view, from: p, distance: distance, near: senses.near, probe: probe, random: &random)
        }

        if hostile && (aware || notices) {
            if notices {
                target = view.spot
                unseen = 0
            }
            if !aware {
                aware = true
                cry(.notice, &random)
            }

            if poll && attacksNow(far: senses.near >> 1 < distance, random: &random) {
                state = relentless ? .haunt : .chase
                turning = false
                avoiding = false
            } else {
                wait += delta
            }
        }

        if !notices && aware { forget(delta, chance: 4096, poll: poll, random: &random) }
    }

    /// One chance in 16 after 2.5 s, or in 32 while Harry keeps away. The prologue adds one in 16 after a second.
    private func attacksNow(far: Bool, random: inout CombatRandom) -> Bool {
        // Every map draws the first roll.
        if random.rand16(.decision) & 15 == 0 && relentless && wait > 4096 { return true }
        if random.rand16(.decision) & 15 == 0 && wait > 10240 { return true }
        return random.rand16(.decision) & 31 == 0 && far
    }

    /// Turn to a random way near the last known spot, or off a wall.
    private mutating func roam(
        delta: Int, poll: Bool, from p: Vector, probe: some PursuitProbe, random: inout CombatRandom
    ) {
        if poll && !turning && !avoiding {
            let away = SIMD2(p.x - target.x, p.z - target.y)
            if strays(max(abs(away.x), abs(away.y)), random: &random) {
                // 0.5 m around the spot on a stroll, otherwise 4 m.
                let radius = strolling ? 2048 : 16384
                let x = random.rand16(.patrol) % (2 * radius) - radius - away.x
                let z = random.rand16(.patrol) % (2 * radius) - radius - away.y
                heading = CombatAngles.angle(x, z)
                turning = true
            }
        }

        // An obstacle within 1 m. Look for a way that is free for 3.5 m.
        if !avoiding && probe.blocked(yaw: yaw, distance: 4096) {
            heading = probe.fallback(yaw: yaw, distance: 14336, random: &random) ?? yaw + 2048
            avoiding = true
        }

        // 45 degrees a second.
        let turn = GroanerMovement.signed(heading - yaw), threshold = (delta >> 4) + 1
        if abs(turn) > threshold {
            steer(rate: delta >> 3, threshold: threshold, turn: turn)
        } else {
            turning = false
            avoiding = false
        }
    }

    /// Always beyond 4 m. Closer in, the odds grow with the distance.
    private func strays(_ distance: Int, random: inout CombatRandom) -> Bool {
        if random.rand16(.patrol) & 511 == 0 || distance > 16384 { return true }
        return random.rand16(.patrol) & 127 == 0 && random.rand16(.patrol) & 4095 < (distance << 12) / 16384
    }

    /// The stroll ends for good when Harry comes within 2 m.
    private mutating func stroll(
        _ view: StalkerView, from p: Vector, distance: Int, near: Int, probe: some PursuitProbe,
        random: inout CombatRandom
    ) {
        if view.step.control > 0 {
            if random.rand16(.patrol) & 1023 == 0 { turning = false }
            if random.rand16(.patrol) & 1023 == 0 { avoiding = false }
        }

        let way = SIMD2(view.point.x - p.x, view.point.z - p.z)
        if distance < 8192 && distance < near && !probe.wall(before: way) {
            wait = 20480
            hostile = true
            strolling = false
        }
    }
}

// MARK: - Swipe

extension StalkerControl {
    /// Stalker_Control_5. Track Harry until the paw comes down, and keep
    /// him 0.7–0.9 m away.
    private mutating func swipe(_ view: StalkerView, from p: Vector) {
        guard clock.playback.motion != .walk else {
            state = .wander
            attacking = false
            return
        }

        let delta = view.step.delta
        switch clock.playback.frame {
        case 62...64: speed = 0
        case 50...61:
            let harry = EnemyBearing(view.point &- p, yaw: yaw)
            for _ in 0..<6 {
                steer(
                    rate: (delta * 341) >> 12, threshold: ((delta / 3) >> 3) + 1,
                    turn: GroanerMovement.signed(harry.heading - yaw))
            }
            if harry.distance > 3686 {
                walk(at: Self.walkSpeed, by: Self.stepGain, delta: delta)
            } else if harry.distance < Self.tooClose {
                walk(at: -Self.walkSpeed, by: Self.stepGain, delta: delta)
            } else {
                walk(at: 0, by: Self.brake, delta: delta)
            }
        default: accelerate(to: 0, by: Self.brake, delta: delta)
        }
    }
}
