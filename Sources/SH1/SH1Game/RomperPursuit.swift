import SH1Assets

/// Romper controls 1...4: crouch, wander, chase and creep around an
/// obstacle. Speeds added per update and rolls with a fixed chance per
/// update wait for the PAL poll. Everything else scales with the step.
extension RomperControl {
    enum Sight {
        /// The crouch and the walk. The cone narrows quadratically, by day from 5.8 m ahead to 1.8 m behind JACK.
        static func calm(_ light: EnemyLight) -> EnemySight {
            switch light {
            case .day: EnemySight(base: 7372, reach: 16384, power: 2)
            case .lamp: EnemySight(base: 12288, reach: 28672, power: 2)
            case .dark: EnemySight(base: 4096, reach: 4096, power: 2)
            }
        }

        /// The run and the way around an obstacle. By day 8.5 m ahead and 2.5 m behind.
        static func alert(_ light: EnemyLight) -> EnemySight {
            switch light {
            case .day: EnemySight(base: 10240, reach: 24576, power: 1)
            case .lamp: EnemySight(base: 12288, reach: 32768, power: 1)
            case .dark: EnemySight(base: 3276, reach: 8192, power: 1)
            }
        }
    }

    /// func_80070360. Q12 factors of Harry's noise in each control.
    private enum Hearing {
        static let crouch = 1638, wander = 614, chase = 819
    }

    /// Los_CharaHeadingAngleGet returns a full turn when every way is shut.
    private static let noWay = 4096
    /// Probe ahead of JACK while creeping, 2.5 m. Also his longest route.
    private static let probe = 10240

    mutating func pursue(
        _ view: RomperView, from p: Vector, probe: some PursuitProbe, assets: RomperAssets,
        random: inout CombatRandom, hidden: () -> Bool
    ) {
        let previous = control
        switch control {
        case .crouch: crouch(view, from: p, random: &random, hidden: hidden)
        case .wander: wander(view, from: p, probe: probe, assets: assets, random: &random, hidden: hidden)
        case .chase: chase(view, from: p, probe: probe, assets: assets, random: &random, hidden: hidden)
        case .creep: creep(view, from: p, probe: probe, random: &random, hidden: hidden)
        default: break
        }

        if control != previous { wait = 0 }
    }

    private func notices(_ view: RomperView, from p: Vector, sight: EnemySight, hearing: Int?, hidden: () -> Bool)
        -> Bool
    {
        let player = EnemyBearing(view.player.point &- p, yaw: yaw)
        if let hearing, (hearing * view.noise) >> 12 > player.distance >> 8 { return true }
        return sight.covers(player) && !hidden()
    }

    private mutating func steer(rate: Int, threshold: Int) {
        let turn = GroanerMovement.signed(heading - yaw)
        if abs(turn) > threshold { yaw += turn.signum() * rate } else { yaw = heading }
    }

    /// Distance to the remembered point, measured from it as in the source.
    private func range(from p: Vector) -> Int {
        EnemyBearing([p.x - target.x, 0, p.z - target.y], yaw: yaw).distance
    }

    private func offset(from p: Vector) -> SIMD2<Int> { target &- SIMD2(p.x, p.z) }
}

// MARK: - Crouch and wander

extension RomperControl {
    // Romper_Control_1. JACK gets up on his own about once in 4096 updates.
    private mutating func crouch(_ view: RomperView, from p: Vector, random: inout CombatRandom, hidden: () -> Bool) {
        let aware = notices(
            view, from: p, sight: Sight.calm(view.light),
            hearing: view.difficulty == .easy ? nil : Hearing.crouch, hidden: hidden)
        speed = max(0, speed - view.step.delta * 15)
        guard clock.motion == .crouch && clock.active else { return }

        let restless = view.step.control > 0 && random.rand16(.decision) & 4095 == 0
        if restless || aware {
            control = .wander
            clock.link(.walk)
        }
    }

    // Romper_ControlWalkForward. The chase starts once the run-up ends.
    private mutating func wander(
        _ view: RomperView, from p: Vector, probe: some PursuitProbe, assets: RomperAssets,
        random: inout CombatRandom, hidden: () -> Bool
    ) {
        let delta = view.step.delta, poll = view.step.control > 0
        // 30 degrees a second.
        steer(rate: (delta * 341) >> 12, threshold: ((delta / 3) >> 3) + 1)

        if yaw == heading || probe.blocked(yaw: yaw, distance: 4096) {
            let way = offset(from: p)
            let turn = GroanerMovement.signed(yaw - CombatAngles.angle(way.x, way.y))
            // More than 15 degrees off.
            if abs(turn) > 170 && poll && random.rand16(.decision) & 15 == 0 {
                heading = probe.heading(toward: way, distance: 4096, approach: true, random: &random) ?? Self.noWay
            }
        }

        if range(from: p) < 4096 {
            let distance = random.rand16(.patrol) % 20480
            target = home &+ GroanerMovement.offset(distance, along: random.rand16(.patrol) & 4095)
        }

        if poll { walkCycle(assets) }
        let aware = notices(
            view, from: p, sight: Sight.calm(view.light),
            hearing: view.difficulty == .easy ? nil : Hearing.wander, hidden: hidden)
        if aware && clock.motion == .walk && clock.active {
            clock.link(.startRun)
            // Enter the run on the foot that is already forward.
            entry = (149...156).contains(clock.frame) ? 7 : 18
            detected = true
        }
    }
}

// MARK: - Chase

extension RomperControl {
    // Romper_Control_3. Steering stops while a leg pushes off, and each
    // stride then plans one route from its second free update on.
    private mutating func chase(
        _ view: RomperView, from p: Vector, probe: some PursuitProbe, assets: RomperAssets,
        random: inout CombatRandom, hidden: () -> Bool
    ) {
        let delta = view.step.delta
        if view.step.control > 0 { runCycle(assets) }

        if notices(
            view, from: p, sight: Sight.alert(view.light),
            hearing: view.difficulty == .easy ? nil : Hearing.chase, hidden: hidden)
        {
            // Half a second ahead of Harry.
            let lead = GroanerMovement.offset(view.player.speed, along: view.player.heading) &>> 1
            target = SIMD2(view.player.point.x, view.player.point.z) &+ lead
            unseen = 0
        } else {
            unseen &+= UInt16(truncatingIfNeeded: delta)
        }

        if (112...114).contains(clock.frame) || (121...126).contains(clock.frame) {
            planned = false
            settled = false
            return
        }

        guard settled else {
            settled = true
            return
        }

        let distance = range(from: p)
        if !planned {
            planned = true
            plan(view, distance: distance, from: p, probe: probe, random: &random)
        }

        // Three passes at 90 degrees a second each.
        for _ in 0..<3 { steer(rate: delta >> 2, threshold: (delta >> 3) + 1) }

        if cooldown {
            wait += delta
            // 1.8 m or 1.8 s after the previous jump.
            if distance > 7372 || wait > 7372 {
                wait = 0
                cooldown = false
            }
        }

        tryLeap(player: view.player.point &- p, distance: distance, available: view.canLeap)
    }

    private mutating func plan(
        _ view: RomperView, distance: Int, from p: Vector, probe: some PursuitProbe,
        random: inout CombatRandom
    ) {
        let way = offset(from: p)
        let bearing = EnemyBearing([way.x, 0, way.y], yaw: yaw)
        let turn = abs(bearing.turn)
        func reach(_ limit: Int) -> Int { ((3840 + random.rand16(.steering) % 512) * limit) >> 12 }

        if cooldown || turn * 8 >= distance {
            // Too close to turn in time, or fresh from a jump. Run away from Harry.
            heading =
                probe.heading(
                    toward: way, distance: reach(Self.probe), approach: false,
                    random: &random) ?? Self.noWay
        } else if turn < 682 && distance < 24576
            && !probe.wall(before: [view.player.point.x - p.x, view.player.point.z - p.z])
        {
            // Within 60 degrees and 6 m with a clear way.
            heading = bearing.heading
        } else {
            heading =
                probe.heading(
                    toward: way, distance: reach(max(819, min(distance - 819, Self.probe))),
                    approach: true, random: &random) ?? Self.noWay
        }

        // The ray follows the way JACK still faces, up to 1.67 m.
        let ahead = heading == bearing.heading ? min(distance, 6826) : 6826
        let blocked = probe.blocked(yaw: yaw, distance: ahead)
        if unseen > 4096 && random.rand16(.decision) & 15 == 0 {
            control = .crouch
            clock.link(.crouch)
            heading = yaw
            return
        }

        // The arc of the turn needs this much room.
        let room = ((4096 - CombatAngles.sine((turn >> 1) + 1024)) * Self.probe) >> 12
        guard blocked || heading == Self.noWay || distance < room else { return }

        if heading == Self.noWay { heading = yaw + 2048 }
        if !(115...120).contains(clock.frame) {
            control = .creep
            clock.link(.creep)
            entry = 0
            speed = 0
            wait = 0
        }
    }
}

// MARK: - Creep

extension RomperControl {
    // Romper_Control_4. Pick a free way for one to three seconds and
    // return to the run once 2.5 m ahead are clear at the loop's start.
    private mutating func creep(
        _ view: RomperView, from p: Vector, probe: some PursuitProbe,
        random: inout CombatRandom, hidden: () -> Bool
    ) {
        let delta = view.step.delta
        // Only the easy level listens here, unlike every other control.
        if notices(
            view, from: p, sight: Sight.alert(view.light),
            hearing: view.difficulty == .easy ? Hearing.chase : nil, hidden: hidden)
        {
            target = SIMD2(view.player.point.x, view.player.point.z)
            unseen = 0
        } else {
            unseen &+= UInt16(truncatingIfNeeded: delta)
        }

        let blocked = probe.blocked(yaw: yaw, distance: Self.probe)
        if wait == 0 || (blocked && wait > 0) {
            let near = EnemyBearing(view.player.point &- p, yaw: yaw).distance < 2048
            heading =
                probe.heading(toward: offset(from: p), distance: Self.probe, approach: !near, random: &random)
                ?? probe.fallback(yaw: yaw, distance: Self.probe, random: &random) ?? Self.noWay
            // A negative wait keeps the way until JACK clears the obstacle.
            wait = blocked ? -(random.rand16(.decision) % 4096 + 4096) : random.rand16(.decision) % 8192 + 4096
        }
        wait = wait > 0 ? max(0, wait - delta) : min(0, wait + delta)

        // Three passes at 45 degrees a second each.
        for _ in 0..<3 { steer(rate: delta >> 3, threshold: (delta >> 4) + 1) }

        if (131...132).contains(clock.frame) && !probe.blocked(yaw: yaw, distance: Self.probe) {
            clock.link(.resumeRun)
            speed = 0
            return
        }

        // Up to 2.4 m/s facing the chosen way, changing by 1.2 m/s each second.
        let facing = 2048 - abs(GroanerMovement.signed(heading - yaw))
        let limit = (facing * 2 * 9830) >> 12, change = (delta * 4915) >> 12
        speed = speed > limit ? max(limit, speed - change) : min(limit, speed + change)
    }
}
