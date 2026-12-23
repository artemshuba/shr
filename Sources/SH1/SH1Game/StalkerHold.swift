import SH1Assets

/// Stalker_Control_6: the grab, and then the hold until Harry breaks free.
extension StalkerControl {
    /// What an update of the hold does to Harry.
    enum Grip: Equatable {
        case caught
        /// Damage of attack 50 in Q12 HP. It bypasses Combat_HitApply, so there
        /// is neither blood nor a reaction to the side.
        case drained(Int)
    }

    /// Distance it keeps to Harry in front of him and behind him, 0.53 and 0.38 m.
    private static let frontArm = 2170, backArm = 1556
    /// While holding, 0.01 m to either side of that is close enough.
    private static let slack = 41
    /// It pulls itself towards Harry within 45 degrees.
    private static let aim = 512
    /// Q12 acceleration, 1.5, to stand still.
    private static let brake = 6144
    /// Harry got away once he is more than 2 m off.
    private static let escape = 8192

    /// `wait` starts here, so the first drain comes after 0.5 s.
    private static let headStart = 4096
    /// A drain follows after 1.5 s, less a random part of half a second.
    private static let drainTime = 6144, drainSpread = 2048
    /// Attack 50 takes 85 to 116 percent of 12 HP.
    private static let drain = 12 * 4096, leastShare = 85, shareMask = 31

    /// The attack comes before playback, so it sees the previous update's key.
    mutating func hold(
        _ view: StalkerView, from p: Vector, reach: Int, eye: SIMD3<Float>, player: BodyVolume?,
        collision: TownCollision, assets: StalkerAssets, random: inout CombatRandom
    ) -> Grip? {
        let delta = view.step.delta
        accelerate(to: 0, by: Self.brake, delta: delta)

        let harry = EnemyBearing(view.point &- p, yaw: yaw)
        let playback = clock.playback
        var step = 0
        if abs(harry.turn) < Self.aim, playback.active, let arm = lungeArm, harry.distance > arm { step = delta }

        // Three passes at 45 degrees a second each.
        for _ in 0..<3 {
            steer(
                rate: delta >> 3, threshold: (delta >> 4) + 1, turn: GroanerMovement.signed(harry.heading - yaw))
        }

        var grip: Grip?
        if caught {
            if playback.active, let arm = holdArm, abs(harry.distance - arm) > Self.slack {
                step = min(delta, harry.distance - arm)
            }
            yaw = harry.heading
            grip = squeeze(view, random: &random)
        } else if StalkerGrab.keys.contains(playback.frame) {
            let landed = grab.lands(
                clock, position: p, reach: reach, eye: eye, yaw: yaw, player: player, collision: collision,
                assets: assets)
            // Combat_HitApply draws the damage even though there is none.
            if landed { _ = random.damageQ12(StalkerGrab.attack.damage) }

            // Combat_AttackPerform reports any attack that Harry has not
            // answered yet, so a hit by someone else passes for a catch.
            if landed || view.struck {
                caught = true
                attacking = false
                wait = Self.headStart
            }
            grip = landed ? .caught : nil
        } else if (playback.active && holdArm != nil) || harry.distance > Self.escape {
            attacking = false
            fall(.letGo)
        }

        pull = GroanerMovement.offset(step, along: yaw)
        return grip
    }

    private var lungeArm: Int? {
        switch clock.playback.motion {
        case .grabFront: Self.frontArm
        case .grabBehind: Self.backArm
        default: nil
        }
    }

    private var holdArm: Int? {
        switch clock.playback.motion {
        case .holdFront: Self.frontArm
        case .holdBehind: Self.backArm
        default: nil
        }
    }

    /// Hurt Harry at intervals until he breaks free. His death does not end it.
    private mutating func squeeze(_ view: StalkerView, random: inout CombatRandom) -> Grip? {
        guard view.struck else {
            caught = false
            fall(.shakenOff)
            return nil
        }

        wait += view.step.delta
        guard wait > Self.drainTime else { return nil }

        let share = Self.leastShare + (random.rand16(.damage) & Self.shareMask)
        wait = random.rand16(.damage) % Self.drainSpread
        return .drained(Self.drain * share / 100)
    }

    private mutating func fall(_ motion: StalkerMotion) {
        state = .down
        grabbing = false
        clock.link(motion)
    }
}
