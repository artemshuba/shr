import SH1Assets

/// Controls 7 and 8 and the motion of 9 and 10: standing after a hit, getting
/// up and lying on the ground.
extension StalkerControl {
    /// The pose that a Stalker lies in until it gets up or dies.
    enum RestingPose {
        case back, front, thrown

        /// The scatter of the pool around the body.
        var pool: BloodLayout {
            switch self {
            case .back: .mumblerBack
            case .front: .mumblerFront
            case .thrown: .mumblerThrown
            }
        }
        var twitch: StalkerMotion {
            switch self {
            case .back: .hitBack
            case .front: .hitFront
            case .thrown: .hitThrown
            }
        }

        var rise: StalkerMotion {
            switch self {
            case .back: .riseBack
            case .front: .riseFront
            case .thrown: .riseThrown
            }
        }

        var death: StalkerMotion {
            switch self {
            case .back: .dieBack
            case .front: .dieFront
            case .thrown: .dieThrown
            }
        }
    }

    /// Q12 deceleration of a push, 1.5.
    private static let friction = 6144

    var restingPose: RestingPose? {
        guard clock.playback.active else { return nil }

        return switch clock.playback.motion {
        case .downBack: .back
        case .downFront: .front
        case .downThrown: .thrown
        default: nil
        }
    }

    /// The pose of the body once the dying motion is over.
    var finalPose: RestingPose? {
        guard clock.playback.active else { return nil }

        return switch clock.playback.motion {
        case .deadBack: .back
        case .deadFront: .front
        case .deadThrown: .thrown
        default: nil
        }
    }

    /// Stalker_Control_7. One chance in four to go on, once the push is over.
    mutating func recover(_ step: CombatStep, random: inout CombatRandom) {
        coast(delta: step.delta)
        if standsUp(step, random: &random) && slide == nil { resume() }
    }

    /// Stalker_Control_8. `hidden` answers whether the street hides Harry.
    mutating func rise(
        _ view: StalkerView, from p: Vector, assets: StalkerAssets, random: inout CombatRandom, hidden: () -> Bool
    ) {
        let delta = view.step.delta, key = clock.playback.frame
        helpless = false
        coast(delta: delta)
        // The original slows it twice here, even during a push.
        accelerate(to: 0, by: Self.friction, delta: delta)

        // It comes off its back about 0.7 m further on.
        switch key {
        case 110...116: shift(1228, keys: 7, delta: delta, assets: assets)
        case 117...120: shift(1228, keys: 4, delta: delta, assets: assets)
        case 121...123: shift(409, keys: 4, delta: delta, assets: assets)
        default: break
        }

        // From here on a hit finds it on its feet.
        switch key {
        case 121...128, 149...157, 171...175: rising = false
        default: break
        }

        if standsUp(view.step, random: &random) { resume() }

        let harry = EnemyBearing(view.point &- p, yaw: yaw)
        let sees = StalkerSenses(view.light, short: shortSighted).rising.covers(harry) && !hidden()
        if sees || StalkerSenses.hears(view.noise, at: harry.distance, keenness: 4096) { target = view.spot }
    }

    /// The motion of Stalker_Control_9. Every fall moves the body along.
    mutating func slump(delta: Int, assets: StalkerAssets) {
        coast(delta: delta)
        let motion = clock.playback.motion, active = clock.playback.active
        func shift(_ distance: Int, keys: Int, back: Bool) {
            self.shift(distance, keys: keys, back: back, delta: delta, assets: assets)
        }

        // These keys count during links too.
        switch clock.playback.frame {
        case _ where motion == .fallBack && !active: shift(614, keys: 1, back: true)
        case 395...402: shift(4096, keys: 8 - clock.entry, back: true)
        case 407...412: shift(2048, keys: 5, back: false)
        case 0...3: shift(409, keys: 4, back: true)
        case 9...17: shift(1228, keys: 9, back: true)
        case 4...6: shift(1638, keys: 3, back: true)
        case 20...23: shift(409, keys: 5, back: false)
        case 27...32: shift(1228, keys: 6, back: false)
        case 159...167 where motion == .sinkThrown: shift(1228, keys: 8, back: true)
        case 96...100 where motion == .shakenOff && active: shift(819, keys: 5, back: true)
        default: break
        }
    }

    mutating func beginRise(from pose: RestingPose) {
        state = .rise
        rising = true
        clock.link(pose.rise)
    }

    mutating func die(in pose: RestingPose) {
        state = .dead
        clock.link(pose.death)
    }

    /// Slow down on its own. travel does that during a push.
    mutating func coast(delta: Int) {
        walk(at: 0, by: Self.friction, delta: delta)
    }

    /// A push loses its speed and then hands the body back to its legs.
    mutating func brakeSlide(delta: Int) {
        guard slide != nil else { return }

        accelerate(to: 0, by: Self.friction, delta: delta)
        if speed == 0 { slide = nil }
    }

    private func standsUp(_ step: CombatStep, random: inout CombatRandom) -> Bool {
        clock.playback.motion == .stand && clock.playback.active && step.control > 0
            && random.rand16(.decision) & 3 == 0
    }

    private mutating func resume() {
        state = relentless ? .haunt : .chase
        clock.origin = StalkerClock.afterStand
        clock.entry = clock.playback.frame - 427
        clock.link(.walk)
    }

    /// Move by the share of a Q12 distance that the clip covers in this step.
    private mutating func shift(_ distance: Int, keys: Int, back: Bool = false, delta: Int, assets: StalkerAssets) {
        let track = assets.tracks[clock.playback.motion]
        let rate = clock.playback.active ? track.rate : track.link
        let step = distance * ((rate * delta) >> 12) / (keys << 12)
        pull = GroanerMovement.offset(step, along: back ? yaw + 2048 : yaw)
    }
}
