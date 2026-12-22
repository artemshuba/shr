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
        timer = max(0,min(35 * 4096,timer))
    }
}

/// HARRY_BASE_ANIM_INFOS. Control and sound read the incoming key.
/// Anim_BlendLinear keeps that key until the end of the link. At the
/// midpoint only the animation time, used by the skeleton, changes.
struct PlayerLocomotion: Sendable {
    struct Input {
        let step: CombatStep
        let actors: [ActorCylinder]
        let phase: CombatScene.Phase
        let health: Int
    }

    enum Motion: Int {
        case walk = 2, run, back, stepLeft, stepRight, runLeft, runRight
        case wallRight, wallLeft, stumble, turnLeft, turnRight, quickRight, quickLeft
        case jumpBack, look, stopLeft, stumbleLeft, stopRight, stumbleRight
        case idle = 26, exhausted

        var track: (keys: ClosedRange<Int>, blend: Int, fps: Int) {
            switch self {
            case .idle: (503...542,5,10)
            case .exhausted: (543...567,5,0)
            case .walk: (1...23,50,22)
            case .run: (26...45,20,30)
            case .back: (46...69,20,23)
            case .stepLeft: (70...94,50,30)
            case .stepRight: (95...119,50,30)
            case .runLeft: (121...133,20,20)
            case .runRight: (136...148,20,20)
            case .wallRight: (150...159,50,15)
            case .wallLeft: (160...169,50,15)
            case .stumble: (170...179,50,15)
            case .turnLeft: (180...192,50,15)
            case .turnRight: (193...205,50,15)
            case .quickRight: (206...217,50,28)
            case .quickLeft: (219...230,50,28)
            case .jumpBack: (240...247,10,10)
            case .look: (248...320,50,7)
            case .stopLeft: (321...336,50,20)
            case .stumbleLeft: (337...349,50,15)
            case .stopRight: (350...365,50,20)
            case .stumbleRight: (366...378,50,15)
            }
        }

        var loops: Bool {
            switch self {
            case .walk, .run, .back, .stepLeft, .stepRight, .runLeft, .runRight,
                 .turnLeft, .turnRight, .look, .idle, .exhausted: true
            default: false
            }
        }

        var running: Bool { self == .run || self == .runLeft || self == .runRight }

        var effort: PlayerExhaustion.Effort {
            if running { return .running }
            switch self {
            case .idle, .exhausted, .turnLeft, .turnRight, .wallRight, .wallLeft, .stumble, .stumbleLeft, .stumbleRight:
                return .resting
            default: return .moving
            }
        }
    }

    private(set) var exhaustion = PlayerExhaustion()
    private(set) var motion = Motion.idle
    private(set) var linking = true
    private(set) var key = 503
    private(set) var alpha = 0
    private(set) var time = 503 * 4096
    private(set) var keyRate = 10 * 4096
    private var resetIdle = false
    private var breathPlayed = false
    private(set) var breath = false

    init(exhaustion: PlayerExhaustion = PlayerExhaustion()) { self.exhaustion = exhaustion }

    var status: Int { motion.rawValue * 2 + (linking ? 0 : 1) }

    var sample: PoseSample {
        let keys = motion.track.keys
        if linking {
            return PoseSample(frame: key, next: keys.lowerBound, fraction: Float(alpha)/4096)
        }
        let next = key < keys.upperBound ? key+1 : motion.loops ? keys.lowerBound : key
        return PoseSample(frame: key, next: next, fraction: Float(time & 4095)/4096)
    }

    func presented(from old: Self, fraction: Float) -> PoseSample {
        let keys = motion.track.keys
        if linking || old.linking || motion != old.motion {
            let from = old.linking || motion != old.motion ? old.key : key
            let a = old.linking ? Float(old.alpha) / 4096 : 0
            let b = linking ? Float(alpha) / 4096 : 1
            return PoseSample(frame: from, next: keys.lowerBound, fraction: a + (b-a)*fraction)
        }
        let span = keys.count * 4096
        let travel = time < old.time ? time + span - old.time : time - old.time
        var state = old
        state.time += Int(Float(travel) * fraction)
        if state.time >= (keys.upperBound+1)*4096 { state.time -= span }
        state.key = state.time >> 12
        return state.sample
    }

    private mutating func select(_ next: Motion) {
        guard motion != next else { return }
        motion = next
        linking = true
    }

    private mutating func animate(delta: Int, health: Int) {
        let track = motion.track
        let first = track.keys.lowerBound
        if linking {
            keyRate = track.blend * 4096
            alpha += track.blend * delta
            time = (alpha >= 2048 ? first : key) * 4096
            if alpha >= 4096 {
                key = first
                alpha = 0
                linking = false
            }
        } else {
            keyRate = motion == .exhausted ? exhaustion.keyRate(health: health) : track.fps * 4096
            time += (keyRate * delta) >> 12
            if motion.loops {
                let span = track.keys.count * 4096
                time = first * 4096 + (time - first * 4096) % span
            } else {
                time = min(track.keys.upperBound * 4096,time)
            }
            key = time >> 12
        }
    }

    mutating func advance(_ action: TownPlayer.Action, delta: Int, health: Int, phase: CombatScene.Phase) {
        breath = false
        guard delta > 0 else { return }
        let incoming = motion.running
        let canRest = phase == .lowered
        switch action {
        case .idle:
            if canRest && exhaustion.tired(health: health) {
                select(.exhausted)
            } else if motion != .exhausted || resetIdle || !canRest {
                select(.idle)
            }
        case .walk: select(.walk)
        case .run: select(.run)
        case .back: select(.back)
        case .stepLeft: select(.stepLeft)
        case .stepRight: select(.stepRight)
        case .runLeft: select(.runLeft)
        case .runRight: select(.runRight)
        case .turnLeft: select(.turnLeft)
        case .turnRight: select(.turnRight)
        case .aboutFace: select(.quickRight)
        case .wallStop: select(.wallRight)
        }
        let attacking = phase == .reload || phase.strike != nil || phase == .firing
        let effort: PlayerExhaustion.Effort = attacking ? .moving : motion.effort
        exhaustion.update(delta: delta, wasRunning: incoming, effort: effort, activeRun: status >= 7 && !linking)
        resetIdle = status == 55 && !exhaustion.tired(health: health)
        // Player_UpperBodyUpdate calls func_80071620 before Player_AnimUpdate.
        if status == 55 && canRest {
            breath = key >= 551 && !breathPlayed
            breathPlayed = key >= 551
        }
        animate(delta: delta, health: health)
    }
}
