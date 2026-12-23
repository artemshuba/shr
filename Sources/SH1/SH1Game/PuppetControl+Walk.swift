import SH1Assets

/// The states of a puppet that does not fight: patrol, the two idle spawns and its fits.
extension PuppetControl {
    /// 1.4 m/s² up to 0.27 m/s.
    private static let walk = (rate: 5734, limit: 1105)
    /// How far it looks for a free way, 1 m.
    static let lookahead = 4096
    /// Controls 9 and 11 look for a new way on one PAL poll in 64.
    private static let strollOdds = 64
    /// Q12 metres to each side of its spot.
    private static let homeRange = 6144
    /// It runs at Harry from 3 m within 60 degrees.
    private static let charge = (distance: 12288, angle: 682)
    /// Every pause ends in one of four walks, or in a fit in one case out of these.
    private static let patrolFitOdds = 32, wanderFitOdds = 16
    private static let walks: [PuppetMotion] = [.step, .step, .stepLong, .stepUneven]

    /// PuppetNurse_Control9. The first step looks around, the second follows Harry.
    mutating func patrol(_ scene: PuppetScene, random: inout CombatRandom) {
        let harry = scene.bearing(yaw: yaw)
        if step == .entry {
            timer = 0
            heading = scene.probe.fallback(yaw: yaw, distance: Self.lookahead, random: &random) ?? 4096
            step = .first
        }

        let aware = senses(harry, at: harry.distance, in: scene)
        if step == .first && !aware {
            stroll(scene, random: &random)
        } else if !aware {
            step = .first
        } else {
            step = .second
            follow(scene, random: &random)
            let near = harry.distance < (traits.sight * Self.charge.distance) >> 12
            if near && abs(harry.turn) < Self.charge.angle && scene.view.health > 0 { enter(.chase) }
        }

        guard step != .entry && pausing else { return }

        if random.rand16(.decision) % Self.patrolFitOdds == 0 {
            clock.link(random.rand16(.decision) & 0x80 != 0 ? .shudder : .twitch)
            enter(.twitch)
        } else {
            clock.link(Self.walks[(random.rand16(.decision) >> 2) & 3])
        }
    }

    /// PuppetNurse_Control10
    mutating func sway(_ scene: PuppetScene, random: inout CombatRandom) {
        if step == .entry {
            timer = 0
            clock.link(.sway)
            step = .first
        }

        let harry = scene.bearing(yaw: yaw)
        guard senses(harry, at: harry.distance, in: scene) else { return }

        enter(.patrol)
        clock.link(random.rand16(.decision) & 0x80 != 0 ? .twitch : .shudder)
    }

    /// PuppetNurse_Control11. A fit that starts here still walks on for the rest of the update.
    mutating func wander(_ scene: PuppetScene, random: inout CombatRandom) {
        if step == .entry {
            timer = 0
            clock.link(.pause)
            heading = scene.probe.fallback(yaw: yaw, distance: Self.lookahead, random: &random) ?? 4096
            step = .first
        }

        if pausing {
            if random.rand16(.decision) % Self.wanderFitOdds == 0 {
                enter(random.rand16(.decision) & 0x80 != 0 ? .twitch : .shudder)
            } else {
                clock.link(Self.walks[(random.rand16(.decision) >> 2) & 3])
            }
        }

        let harry = scene.bearing(yaw: yaw)
        guard !senses(harry, at: harry.distance, in: scene) else {
            enter(.patrol)
            return
        }

        accelerate(to: Self.walk.limit, by: Self.walk.rate, delta: scene.delta)
        if scene.poll && random.rand16(.patrol) % Self.strollOdds == 0 {
            let x = home.x + random.rand16(.patrol) % (Self.homeRange * 2) - Self.homeRange
            let z = home.y + random.rand16(.patrol) % (Self.homeRange * 2) - Self.homeRange
            head(for: [x, z], in: scene, random: &random)
        }
        turn(toHeading: scene.delta)
    }

    /// PuppetNurse_Control6_7
    mutating func suffer(_ scene: PuppetScene) {
        if step == .entry {
            scene.cry(state == .twitch ? .moan : .groan)
            clock.link(state == .twitch ? .twitch : .shudder)
            step = .first
        }
        rest(scene)
    }

    /// The end of controls 2, 6, 7 and 13.
    mutating func rest(_ scene: PuppetScene) {
        if settled { enter(.patrol) }
        accelerate(to: 0, by: Self.brake, delta: scene.delta)
    }

    /// Los_CharaHeadingAngleGet
    mutating func head(for point: SIMD2<Int>, in scene: PuppetScene, random: inout CombatRandom) {
        let offset = point &- [scene.position.x, scene.position.z]
        heading =
            scene.probe.heading(toward: offset, distance: Self.lookahead, approach: true, random: &random) ?? 4096
    }

    /// sharedFunc_800CEEE0
    private mutating func stroll(_ scene: PuppetScene, random: inout CombatRandom) {
        accelerate(to: (traits.pace * Self.walk.limit) >> 12, by: Self.walk.rate, delta: scene.delta)
        if scene.poll && random.rand16(.patrol) % Self.strollOdds == 0 {
            heading = scene.probe.fallback(yaw: yaw, distance: Self.lookahead, random: &random) ?? 4096
        }
        turn(toHeading: scene.delta)
    }

    /// sharedFunc_800CF0B4. It draws one number that nothing uses.
    private mutating func follow(_ scene: PuppetScene, random: inout CombatRandom) {
        accelerate(to: (traits.pace * Self.walk.limit) >> 12, by: Self.walk.rate, delta: scene.delta)
        if scene.poll {
            _ = random.rand16(.patrol)
            head(for: [scene.view.point.x, scene.view.point.z], in: scene, random: &random)
        }
        turn(toHeading: scene.delta)
    }
}
