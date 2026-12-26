import SHCore
import SH1Assets

/// Exhaustion is a timer in seconds, independent of distance travelled.
/// The lower controller charges its incoming state. func_8007B924 then
/// applies a second change using the outgoing state and current clip.
struct PlayerExhaustion: Sendable {
    enum Effort {
        case running, resting, moving
    }

    private(set) var timer: Int

    init(timer: Int = 0) { self.timer = timer }

    func tired(health: Int) -> Bool { timer >= 10 * 4096 || health < 30 * 4096 }

    func keyRate(health: Int) -> Int {
        health < 30 * 4096 ? 40 * 4096 - health : timer & ~4095
    }

    mutating func update(delta: Int, wasRunning: Bool, effort: Effort, activeRun: Bool) {
        if wasRunning { timer += delta }
        switch effort {
        case .running: if activeRun { timer += delta }
        case .resting: timer -= 2 * delta
        case .moving: timer -= delta
        }
        timer = max(0, min(35 * 4096, timer))
    }
}

/// HARRY_BASE_ANIM_INFOS. Control and sound read the incoming key.
/// Anim_BlendLinear keeps that key until the end of the link. At the
/// midpoint only the animation time, used by the skeleton, changes.
package struct PlayerLocomotion: Sendable {
    package enum Motion: Int, CaseIterable, Sendable {
        case walk = 2, run, back, stepLeft, stepRight, runLeft, runRight
        case wallRight, wallLeft, stumble, turnLeft, turnRight, quickRight, quickLeft
        case jumpBack, look, stopLeft, stumbleLeft, stopRight, stumbleRight
        case idle = 26, exhausted

        var linkStatus: Int { rawValue * 2 }
        var activeStatus: Int { linkStatus + 1 }

        package var track: (keys: ClosedRange<Int>, blend: Int, fps: Int) {
            switch self {
            case .idle: (503...542, 5, 10)
            case .exhausted: (543...567, 5, 0)
            case .walk: (1...23, 50, 22)
            case .run: (26...45, 20, 30)
            case .back: (46...69, 20, 23)
            case .stepLeft: (70...94, 50, 30)
            case .stepRight: (95...119, 50, 30)
            case .runLeft: (121...133, 20, 20)
            case .runRight: (136...148, 20, 20)
            case .wallRight: (150...159, 50, 15)
            case .wallLeft: (160...169, 50, 15)
            case .stumble: (170...179, 50, 15)
            case .turnLeft: (180...192, 50, 15)
            case .turnRight: (193...205, 50, 15)
            case .quickRight: (206...217, 50, 28)
            case .quickLeft: (219...230, 50, 28)
            case .jumpBack: (240...247, 10, 10)
            case .look: (248...320, 50, 7)
            case .stopLeft: (321...336, 50, 20)
            case .stumbleLeft: (337...349, 50, 15)
            case .stopRight: (350...365, 50, 20)
            case .stumbleRight: (366...378, 50, 15)
            }
        }

        var loops: Bool {
            switch self {
            case .walk, .run, .back, .stepLeft, .stepRight, .runLeft, .runRight,
                .turnLeft, .turnRight, .look, .idle, .exhausted:
                true
            default: false
            }
        }

        var turning: Bool { self == .turnLeft || self == .turnRight }
        var running: Bool { self == .run || self == .runLeft || self == .runRight }

        var effort: PlayerExhaustion.Effort {
            if running { return .running }
            switch self {
            case .idle, .exhausted, .turnLeft, .turnRight, .wallRight, .wallLeft, .stumble, .stumbleLeft, .stumbleRight:
                return .resting
            default: return .moving
            }
        }

        /// How fast Player_LowerBodyUpdate throws Harry up from the floor at a key of a run, Q12 m/s. Negative is up.
        func hop(at key: Int) -> Int? {
            switch (self, key) {
            case (.run, 33), (.run, 43): -5120
            case (.runLeft, 125), (.runLeft, 132), (.runRight, 139), (.runRight, 145): -4096
            default: nil
            }
        }
    }

    private(set) var exhaustion = PlayerExhaustion()
    private(set) var motion = Motion.idle
    private(set) var weaponTrack: WeaponTrack?
    private(set) var linking = true
    private(set) var key = 503
    private(set) var alpha = 0
    private(set) var time = 503 * 4096
    private(set) var keyRate = 10 * 4096
    private(set) var resetIdle = false
    private(set) var gaitKey: Int?
    var changingGait: Bool { gaitKey != nil }
    private var destination: Int { gaitKey ?? motion.track.keys.lowerBound }
    private(set) var contact = PlayerFootsteps.Frame(motion: .idle, status: 53, key: 503)

    /// - Parameter alpha: Q12, how far the link from `key` to the idle pose has come.
    init(exhaustion: PlayerExhaustion = PlayerExhaustion(), standing: Bool = false, from key: Int = 503, alpha: Int = 0)
    {
        self.key = key
        self.alpha = alpha
        time = key << 12
        self.exhaustion = exhaustion
        linking = !standing
    }

    var status: Int { weaponTrack?.status ?? (changingGait ? 0 : linking ? motion.linkStatus : motion.activeStatus) }

    var sample: PoseSample {
        if let weaponTrack { return weaponTrack.sample }
        let keys = motion.track.keys
        if linking {
            return PoseSample(frame: key, next: destination, fraction: Float(alpha) / 4096)
        }
        let next = key < keys.upperBound ? key + 1 : motion.loops ? keys.lowerBound : key
        return PoseSample(frame: key, next: next, fraction: Float(time & 4095) / 4096)
    }

    func presented(from old: Self, fraction: Float) -> PoseSample {
        // A cursor in a different bank cannot be interpolated even
        // when both tracks have the same numeric status.
        if old.weaponTrack?.weapon != weaponTrack?.weapon
            || (old.key >= WeaponTrack.firstKey && weaponTrack == nil && key < WeaponTrack.firstKey)
        {
            return sample
        }
        if let track = weaponTrack {
            if track.linking || old.status != track.status { return track.sample }
            let cursor = Float(old.time) + Float(time - old.time) * fraction
            let k = Int(cursor) >> 12
            return PoseSample(
                frame: k, next: min(max(track.start, track.end), k + 1), fraction: cursor / 4096 - Float(k))
        }
        let keys = motion.track.keys
        if linking || old.linking || motion != old.motion {
            let from = old.linking || motion != old.motion ? old.key : key
            let a = old.linking ? Float(old.alpha) / 4096 : 0
            let b = linking ? Float(alpha) / 4096 : 1
            return PoseSample(
                frame: from, next: gaitKey ?? old.gaitKey ?? destination, fraction: a + (b - a) * fraction)
        }
        let span = keys.count * 4096
        let travel = time < old.time ? time + span - old.time : time - old.time
        var state = old
        state.time += Int(Float(travel) * fraction)
        if state.time >= (keys.upperBound + 1) * 4096 { state.time -= span }
        state.key = state.time >> 12
        return state.sample
    }

    mutating func select(_ next: Motion, gaitKey: Int? = nil, restart: Bool = false) {
        guard motion != next || restart || weaponTrack != nil else { return }
        weaponTrack = nil
        self.gaitKey = gaitKey
        motion = next
        linking = true
    }

    mutating func equip(_ row: WeaponTrack.Row, weapon: Weapon, restart: Bool = false, copy: WeaponTrack? = nil) {
        guard weaponTrack?.row != row || weaponTrack?.weapon != weapon || restart else { return }
        weaponTrack = copy ?? WeaponTrack(row, weapon: weapon, key: key, alpha: alpha)
        motion = .idle
        gaitKey = nil
        linking = true
    }

    private mutating func animate(delta: Int, health: Int, pace: StickPace) {
        if var track = weaponTrack {
            track.advance(delta)
            key = track.key
            time = track.time
            alpha = track.alpha
            linking = track.linking
            weaponTrack = track
            return
        }
        let track = motion.track
        let first = track.keys.lowerBound
        if linking {
            let rate = changingGait ? 10 : track.blend
            keyRate = rate * 4096
            alpha += rate * delta
            time = (alpha >= 2048 ? destination : key) * 4096
            if alpha >= 4096 {
                key = destination
                gaitKey = nil
                alpha = 0
                linking = false
            }
        } else {
            keyRate =
                motion == .exhausted
                ? exhaustion.keyRate(health: health) : pace.keyRate(motion, key: key) ?? track.fps * 4096
            time += (keyRate * delta) >> 12
            if motion.loops {
                let span = track.keys.count * 4096
                time = first * 4096 + (time - first * 4096) % span
            } else {
                time = min(track.keys.upperBound * 4096, time)
            }
            key = time >> 12
        }
    }

    // A turn selects an upper state on this update. Its animation
    // starts one update later. Walk/run links explicitly share the lower
    // clock, including the authored mid-stride destination.
    mutating func follow(
        _ lower: Self, prior: Motion, delta: Int, health: Int, pace: StickPace = StickPace()
    ) {
        guard lower.weaponTrack == nil, !lower.changingGait, prior == .idle || prior.turning else {
            self = lower
            return
        }

        exhaustion = lower.exhaustion
        select(prior == .idle ? resting(health: health) : prior)
        animate(delta: delta, health: health, pace: pace)
    }

    /// Player_UpperBodyMainUpdate 3259–3303. The torso of a tired Harry reaches the idle pose before it pants.
    private func resting(health: Int) -> Motion {
        guard exhaustion.tired(health: health) else { return .idle }
        if weaponTrack == nil, motion == .exhausted { return .exhausted }

        return status == Motion.idle.activeStatus ? .exhausted : .idle
    }

    mutating func advance(
        from incoming: Motion, to outgoing: Motion, delta: Int, health: Int,
        phase: WeaponPhase, pace: StickPace = StickPace(), contactStatus: Int? = nil
    ) {
        guard delta > 0 else { return }
        let attacking = phase == .reload || phase.isSwing || phase == .firing
        let effort: PlayerExhaustion.Effort = attacking ? .moving : outgoing.effort
        exhaustion.update(
            delta: delta, wasRunning: incoming.running, effort: effort,
            activeRun: status >= Motion.run.activeStatus && !linking)
        resetIdle = status == Motion.exhausted.activeStatus && !exhaustion.tired(health: health)
        contact = PlayerFootsteps.Frame(
            motion: outgoing, status: contactStatus ?? status, key: key,
            armed: phase != .lowered)
        animate(delta: delta, health: health, pace: pace)
    }
}
