import SH1Assets

/// The reachable controls of LarvalStalker_ControlUpdate. Rolls with a fixed chance per update wait for the PAL
/// poll. Everything else scales with the step.
extension LarvalStalkerControl {
    /// Speeds in Q12 metres a second, 0.3 and 1.
    private static let walkSpeed = 1228, runSpeed = 4096
    /// It can only fall over at this speed, 0.9.
    private static let tripSpeed = 3688
    /// Q12 accelerations, 1.5 on its feet and 0.5 while it falls.
    private static let gain = 6144, slide = 2048
    /// Q12 turns a second: 30 and 60 degrees.
    private static let turnRate = 341, runTurnRate = 682
    /// It stops turning below 1.5 degrees, or 2.9 in retreat.
    private static let turnThreshold = 17, retreatThreshold = 33
    /// It picks a new way this often in flight, 0.8 s.
    private static let wayAge = 3276
    /// How far ahead it looks for walls while it walks and while it stands, 1 and 0.6 m.
    private static let walkSight = 4096, idleSight = 2457
    /// Length of a way to Harry or in retreat, and of a way in flight, 2 and 1.5 m.
    private static let longWay = 8192, fleeWay = 6144

    private func sees(_ scene: Scene, hidden: () -> Bool) -> Bool {
        scene.senses.sight.covers(EnemyBearing(scene.view.point &- scene.point, yaw: yaw)) && !hidden()
    }

    private mutating func turn(by turn: Int, rate: Int = turnRate, threshold: Int = turnThreshold, delta: Int) {
        guard abs(turn) >= threshold else { return }

        yaw += turn > 0 ? (delta * rate) >> 12 : -((delta * rate) >> 12)
    }

    private mutating func turnToHeading(
        rate: Int = turnRate, threshold: Int = turnThreshold, delta: Int
    ) {
        turn(by: GroanerMovement.signed(heading - yaw), rate: rate, threshold: threshold, delta: delta)
    }

    private mutating func beginWatch() {
        state = .watch
        link(.idle)
    }

    // LarvalStalkerControl_2
    mutating func roam(
        _ scene: Scene, probe: some PursuitProbe, hidden: () -> Bool, random: inout CombatRandom
    ) {
        accelerate(to: Self.walkSpeed, by: Self.gain, delta: scene.delta)
        if probe.blocked(yaw: yaw, distance: Self.walkSight)
            || (scene.poll && random.rand16(.patrol).isMultiple(of: 64))
        {
            link(.idle)
            state = .linger
        }

        if sees(scene, hidden: hidden) { beginWatch() }
    }

    // LarvalStalkerControl_3
    mutating func linger(
        _ scene: Scene, probe: some PursuitProbe, hidden: () -> Bool, random: inout CombatRandom
    ) {
        accelerate(to: 0, by: Self.gain, delta: scene.delta)
        if playback.motion == .walk && playback.active { finishTurn(delta: scene.delta) }
        if playback.motion == .idle && playback.active && scene.poll { stir(probe: probe, random: &random) }

        if sees(scene, hidden: hidden) {
            beginWatch()
            heading = 0
        }
    }

    /// Up to 90 degrees to either side, with the legs of a walk.
    private mutating func finishTurn(delta: Int) {
        let change = (delta * Self.turnRate) >> 12, left = heading > 0
        if heading != 0 {
            yaw += left ? change : -change
            heading += left ? -change : change
        }

        if left ? heading <= 0 : heading >= 0 {
            heading = 0
            link(.idle)
        }
    }

    /// Turn, walk on or stay.
    private mutating func stir(probe: some PursuitProbe, random: inout CombatRandom) {
        let blocked = probe.blocked(yaw: yaw, distance: Self.idleSight)
        if (blocked && random.rand16(.patrol).isMultiple(of: 4)) || random.rand16(.patrol).isMultiple(of: 32) {
            heading = random.rand16(.patrol) % 2048 - 1024
            link(.walk)
        } else if random.rand16(.patrol).isMultiple(of: 16) && !blocked {
            state = .roam
            link(.walk)
        }
    }
}

// MARK: - Harry is near

extension LarvalStalkerControl {
    /// It starts to flee at 2 m from a pace of 0.5 m/s. Each step of courage adds 1 m and 1.5 m/s.
    private func fears(_ scene: Scene) -> Bool {
        scene.range < courage * 4096 + 8192 && scene.view.pace > courage * 6144 + 2048
    }

    private mutating func startFlight() {
        state = .flee
        wait = 0
        link(.run)
        avoiding = false
    }

    // LarvalStalkerControl_Idle. A walk and a turn of its body on the spot are out of reach here.
    mutating func watch(_ scene: Scene, probe: some PursuitProbe) -> Bool {
        let p = scene.point, harry = scene.view.point
        guard !probe.wall(before: [harry.x - p.x, harry.z - p.z]), scene.range <= scene.senses.limit else {
            state = .linger
            return false
        }

        accelerate(to: 0, by: Self.gain, delta: scene.delta)
        wait += scene.delta
        // Five seconds, one less for each step of courage.
        if !scene.view.held && wait > 20480 - courage * 4096 {
            state = .approach
            link(.walk)
            wait = 0
            courage = min(courage + 1, 2)
            return false
        }

        guard fears(scene) else { return false }

        startFlight()
        return true
    }

    // LarvalStalkerControl_WalkForward. Flag_2, which would end the approach early, is never set here.
    mutating func approach(_ scene: Scene, probe: some PursuitProbe, random: inout CombatRandom) -> Bool {
        let delta = scene.delta
        accelerate(to: Self.walkSpeed, by: Self.gain, delta: delta)
        guard !fears(scene) else {
            startFlight()
            return true
        }

        if abs(scene.turn) < 512 && scene.range < scene.contact + 204 {
            // Within 0.05 m of Harry it turns away.
            sidle(scene, probe: probe, random: &random)
        } else if scene.range > scene.senses.far {
            if scene.poll && random.rand16(.decision).isMultiple(of: 32) {
                heading = way(to: target, scene, probe: probe, random: &random)
            }
            turnToHeading(delta: delta)
        } else if avoiding {
            turnToHeading(delta: delta)
            if scene.poll && random.rand16(.decision).isMultiple(of: 16) { avoiding = false }
        } else if scene.view.held {
            beginWatch()
        } else {
            turn(by: scene.turn, delta: delta)
        }
        return false
    }

    private mutating func sidle(_ scene: Scene, probe: some PursuitProbe, random: inout CombatRandom) {
        if scene.poll {
            sidling = random.rand16(.decision).isMultiple(of: 8)
            if sidling {
                // A point up to 1.5 m from Harry.
                let x = random.rand16(.decision) % 6144, z = random.rand16(.decision) % 6144
                heading = way(to: target &+ SIMD2(x, z), scene, probe: probe, random: &random)
            }
        }

        if sidling { turnToHeading(delta: scene.delta) } else { turn(by: -scene.turn, delta: scene.delta) }
    }

    private func way(
        to goal: SIMD2<Int>, _ scene: Scene, probe: some PursuitProbe, random: inout CombatRandom
    ) -> Int {
        let p = scene.point
        return probe.heading(
            toward: [goal.x - p.x, goal.y - p.z], distance: Self.longWay, approach: true, random: &random)
            ?? Self.noWay
    }
}

// MARK: - Flight

extension LarvalStalkerControl {
    // LarvalStalkerControl_8. The harder it runs the sooner it falls, tires or slows down to a retreat.
    mutating func flee(_ scene: Scene, probe: some PursuitProbe, random: inout CombatRandom) -> Bool {
        tire(random.rand16(.decision) & 4095, delta: scene.delta)
        run(scene, way: Self.fleeWay, threshold: Self.turnThreshold, probe: probe, random: &random)

        let falls = stumbles(scene, odds: 64, random: &random)
        flight += scene.delta
        // After 5 s. A fall in the same update gives way to it and only leaves its motion.
        if flight > 20480 && scene.poll && random.rand16(.decision).isMultiple(of: 64) {
            flight = 0
            wait = 0
            heading = 0
            state = .retreat
        }
        return falls
    }

    // LarvalStalkerControl_6
    mutating func retreat(_ scene: Scene, probe: some PursuitProbe, random: inout CombatRandom) -> Bool {
        run(scene, way: Self.longWay, threshold: Self.retreatThreshold, probe: probe, random: &random)
        guard !stumbles(scene, odds: 256, random: &random) else { return true }

        // 4.8 m from Harry, 1.2 m less for each step of courage.
        if scene.range > 19660 - courage * 4915 && scene.poll && random.rand16(.decision).isMultiple(of: 32) {
            beginWatch()
            wait = 0
            heading = 0
        }
        return false
    }

    private mutating func run(
        _ scene: Scene, way distance: Int, threshold: Int, probe: some PursuitProbe, random: inout CombatRandom
    ) {
        accelerate(to: Self.runSpeed, by: Self.gain, delta: scene.delta)
        if wait == 0 {
            heading =
                way(from: scene.point, distance: distance, probe: probe, random: &random)
                ?? random.rand16(.steering) & 4095
        }

        wait += scene.delta
        if wait > Self.wayAge { wait = 0 }
        turnToHeading(rate: Self.runTurnRate, threshold: threshold, delta: scene.delta)
    }

    private mutating func stumbles(_ scene: Scene, odds: Int, random: inout CombatRandom) -> Bool {
        guard speed >= Self.tripSpeed, scene.poll, random.rand16(.decision).isMultiple(of: odds) else { return false }

        link(.trip)
        wait = 0
        state = .trip
        return true
    }

    // LarvalStalkerControl_TripOver
    mutating func lie(_ scene: Scene, assets: LarvalStalkerAssets, random: inout CombatRandom) {
        let delta = scene.delta
        tire(random.rand16(.decision) & 2047 + 2048, delta: delta)
        accelerate(to: 0, by: Self.slide, delta: delta)

        switch playback.frame {
        case 86...92:
            // The body falls forward, 0.15 m over the 6 keys.
            let track = assets.tracks[playback.motion]
            let keys = ((playback.active ? track.rate : track.link) * delta) >> 12
            let distance = keys * 614 / 24576
            pull = GroanerMovement.offset(distance, along: yaw)
        case 95...105: speed = 0
        default: break
        }

        if playback.motion == .idle {
            link(.run)
            state = .flee
        }
    }
}
