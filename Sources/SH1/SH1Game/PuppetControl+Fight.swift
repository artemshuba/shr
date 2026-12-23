import SH1Assets

/// The states of a puppet that has come for Harry.
extension PuppetControl {
    /// How far from Harry it wants to stand, 0.76 m, and by how much it may miss that, 0.03 m.
    private static let reach = (distance: 3112, error: 122)
    /// It backs off this slowly when it stands too close, -0.02 m/s.
    private static let backOff = -81
    /// Q12_ANGLE(10), Q12_ANGLE(4) and Q12_ANGLE(10.1). It leaves smaller angles to Harry alone.
    private static let slashError = 113, grabError = 45, chaseError = 114

    /// How long it reaches for Harry before it gives up, 1.5 s.
    private static let patience = 6144

    /// PuppetNurse_Control1
    mutating func slash(_ scene: PuppetScene) {
        guard step != .entry else {
            clock.link(spared && difficulty != .hard ? .slashSlowly : .slash)
            spared = scene.view.held
            timer = 4096
            step = .first
            return
        }

        // One cry for a slash that lands more than a second after it began.
        if timer < 0 && landed {
            timer = 100 * 4096
            scene.cry(.triumph)
        }
        if settled { enter(.patrol) }
        if spared && !scene.view.struck {
            enter(.withdraw)
            return
        }

        let harry = scene.bearing(yaw: yaw)
        let gap = harry.distance - Self.reach.distance
        let limit = gap < -Self.reach.error ? Self.backOff : 0
        accelerate(to: limit, by: Self.brake, delta: scene.delta)
        face(harry, within: Self.slashError, delta: scene.delta)
        timer -= scene.delta
    }

    /// PuppetNurse_Control2
    mutating func stagger(_ scene: PuppetScene) {
        if step == .entry {
            scene.cry(.groan)
            clock.link(.stagger)
            step = .first
        }
        rest(scene)
    }

    /// PuppetNurse_Control5. The first step reaches for Harry for 1.5 s, the second holds him.
    mutating func grab(_ scene: PuppetScene) {
        if step == .entry {
            clock.link(.grab)
            timer = 0
            step = .first
        }
        close(scene)

        switch step {
        case .entry: break
        case .first where landed: step = .second
        case .first:
            if timer > Self.patience {
                enter(.miss)
                return
            }
            if scene.view.held {
                enter(.slash)
                clock.link(.stand)
                return
            }
        case .second:
            guard scene.view.struck else {
                enter(.withdraw)
                return
            }

            // The original adds the damage of its weapon row here, which is zero.
            if timer >= Self.patience { timer = 0 }
        }
        timer += scene.delta
    }

    /// PuppetNurse_Control13
    mutating func miss(_ scene: PuppetScene) {
        if step == .entry {
            clock.link(.retreat)
            step = .first
        }
        rest(scene)
    }

    /// PuppetNurse_Control8. The first step waits longer the less Harry stands across its way.
    mutating func withdraw(_ scene: PuppetScene, random: inout CombatRandom) {
        switch step {
        case .entry:
            timer = abs(GroanerMovement.signed(scene.view.yaw - yaw - 1024))
            step = .first
        case .first:
            if timer < 0 {
                speed = -4096
                clock.link(.retreat)
                step = .second
            }
            timer -= scene.delta
        case .second where settled:
            let next: [State] = [.patrol, .patrol, .patrol, .twitch, .twitch, .patrol, .shudder, .shudder]
            enter(difficulty == .hard ? .patrol : next[(random.rand16(.decision) >> 4) & 7])
        case .second:
            // A new rate on every PAL poll, 0.8 m/s² and up to 0.125 more.
            if scene.poll {
                let rate = 3276 + random.rand16(.decision) % 512
                accelerate(to: 0, by: rate, delta: scene.view.step.control)
            }
        }
    }

    /// PuppetNurse_Control12. It turns to Harry, sets off from its last step and then runs.
    mutating func chase(_ scene: PuppetScene, random: inout CombatRandom) {
        let harry = scene.bearing(yaw: yaw)
        // Its ears take Harry for a tenth farther than he is.
        let aware = senses(harry, at: (harry.distance * 4505) >> 12, in: scene)
        guard scene.view.health >= 0 && aware else {
            enter(.patrol)
            clock.link(.stand)
            return
        }

        if step == .entry {
            guard abs(harry.turn) < Self.chaseError else {
                yaw += (harry.turn > 0 ? 1 : -1) * ((scene.delta * Self.facingRate) >> 12)
                accelerate(to: 0, by: 4096, delta: scene.delta)
                return
            }

            step = .first
        }
        if step == .first {
            guard pausing else { return }

            clock.link(clock.motion == .pause ? .run : .startRun)
            step = .second
            steer(scene, random: &random)
        }
        run(scene)
        steer(scene, random: &random)
    }

    /// The end of control 12. In company it grabs, but only one puppet can hold Harry.
    private mutating func run(_ scene: PuppetScene) {
        let gap = scene.bearing(yaw: yaw).distance - Self.reach.distance
        if abs(gap) > Self.reach.error && !isLinking(to: .startRun) {
            let ahead = gap > 0
            let limit = ahead ? (traits.scale * 7372) >> 12 : Self.backOff  // 1.8 m/s
            accelerate(to: limit, by: ahead ? 32768 : 8192, delta: scene.delta)
        } else {
            accelerate(to: 0, by: 12288, delta: scene.delta)
        }

        if !scene.view.held && scene.view.accompanied {
            if gap < 409 { enter(.grab) }  // 0.1 m
        } else if gap < 614 {  // 0.15 m
            spared = scene.view.protected
            enter(.slash)
            clock.link(.stand)
        }
    }

    /// sharedFunc_800CF7F4. It looks for the way to Harry on every other PAL poll.
    private mutating func steer(_ scene: PuppetScene, random: inout CombatRandom) {
        if scene.poll && random.rand16(.patrol) % 256 >= 128 {
            head(for: [scene.view.point.x, scene.view.point.z], in: scene, random: &random)
        }
        turn(toHeading: scene.delta)
    }

    /// sharedFunc_800CE7C8. It presses against Harry, at 0.78 m from behind and 0.85 m from the front.
    private mutating func close(_ scene: PuppetScene) {
        let harry = scene.bearing(yaw: yaw)
        let opposed = abs(GroanerMovement.signed(scene.view.yaw - yaw)) > 1024
        let gap = harry.distance - (opposed ? 3481 : 3194)
        guard gap <= 2048 else { return }

        let limit =
            switch abs(gap) {
            case 820...: 819  // farther than 0.2 m, at 0.2 m/s
            case 205...: gap > 0 ? 2457 : -2457  // farther than 0.05 m, at 0.6 m/s
            default: 0
            }
        accelerate(to: limit, by: 8192, delta: scene.delta)
        face(harry, within: Self.grabError, delta: scene.delta)
    }
}
