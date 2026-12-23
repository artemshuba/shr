import SH1Assets

/// JACK motion and control share a phase accumulator. Its acceleration
/// is added once per outer update, so gameplay advances it on PAL polls.
struct RomperControl: Sendable {
    /// JACK control dispatch IDs. The motion clock can still be blending
    /// the previous clip when the next controller starts.
    enum State: Int, Sendable {
        case crouch = 1, wander, chase, creep
        case leap = 5, recoil, tumble, retire
        case pin = 10, release
    }

    var control = State.wander
    var clock: RomperPlayback
    var speed = 89
    var fallSpeed = 0
    var drive = 6
    var phase = 0
    var runRate: Int
    var entry = 0
    var yaw: Int
    var previousYaw = 0
    var twist = 0
    var locked = false
    var cooldown = false
    var shouted = false
    var abovePlayer = false
    var drainReady = false
    /// CharaCollisionState_Ignore. The first update of the hold and death set
    /// it, only a release clears it. Killed on top of Harry he stays passable.
    var passable = false
    var holdTime = 0
    var brake = 0
    var heading: Int
    var target: SIMD2<Int>
    var extra = SIMD2<Int>.zero
    var pinTarget: SIMD2<Int>?
    let home: SIMD2<Int>
    /// Time since JACK last saw or heard Harry while chasing. An unsigned
    /// half-word in the original, so it starts over after 16 seconds.
    var unseen: UInt16 = 0
    /// Counts down to the next route while creeping and up to the end of
    /// the cooldown after a jump. A change of control clears it.
    var wait = 0
    /// One route per stride. The first update after the stride only arms it.
    var planned = false
    var settled = false
    /// CharaFlag_Hit. JACK has noticed Harry at least once.
    var detected = false

    init(at point: SIMD2<Int> = .zero, yaw: Int, assets: RomperAssets) {
        self.yaw = yaw
        home = point
        target = point
        heading = yaw
        clock = RomperPlayback(.walk, tracks: assets.tracks)
        runRate = assets.runRate
    }

    private mutating func apply(_ value: Int) {
        // The helper returns (unsignedSum >> 31) + unsignedSum.
        let sum = value < 0 ? value + 1 : value
        drive = Int(Int16(truncatingIfNeeded: drive + sum))
        speed += drive
    }

    mutating func walkCycle(_ assets: RomperAssets) {
        guard (147...162).contains(clock.frame) else {
            apply(0)
            return
        }
        let current = clock.time - 147 * 4096
        if current < phase {
            drive = 6
            phase = 0
            speed = 89
        }
        var change = 0
        for i in 0..<7 {
            let item = assets.walk[i]
            let end = assets.walk[i + 1].x
            guard item.x <= phase && phase < end else { continue }
            let stop = min(current, end)
            change += ((stop - phase) * item.y) >> 12
            phase = stop
            if phase == current { break }
        }
        apply(change)
    }

    mutating func runCycle(_ assets: RomperAssets) {
        guard (109...130).contains(clock.frame) else {
            apply(0)
            return
        }
        let current = clock.time - 109 * 4096
        if current < phase {
            drive = -404
            phase = 0
            speed = -1048
        }
        var change = 0
        // A direct hand-off to key 109 stores -1 for the first update.
        if phase < 0 { phase = current }
        while phase < current {
            let i = phase >> 12
            let stop = min((i + 1) * 4096, current)
            switch stop {
            case 4096, 45056:
                if fallSpeed == 0 { fallSpeed = stop == 4096 ? -0x2a77 : -0x30ff }
            case 28672:
                change = 0
                drive = 274
                speed = 5193
            case 73728:
                change = 0
                drive = 63
                speed = 3056
            default:
                let item = assets.run[i]
                change += ((stop - phase) * item.x) >> 12
                speed += ((stop - phase) * item.y) >> 12
            }
            phase = stop
        }
        let key = current >> 12
        runRate = ((1...6).contains(key) || (11...17).contains(key) ? 12 : 24) * 4096
        apply(change)
    }

    mutating func animate(delta: Int, assets: RomperAssets) {
        let row = assets.tracks[clock.motion]
        var start = row.keys.lowerBound
        var rate = clock.active ? row.rate : row.link
        switch clock.motion {
        case .run, .turnRight, .turnLeft:
            if clock.active { rate = runRate }
        case .creep:
            start += entry
            if clock.active {
                entry = 0
                rate = (max(speed, 6144) * 34078) >> 12
            }
        case .startRun: start += entry
        default: break
        }
        clock.tick(delta: delta, rate: rate, keys: start...row.keys.upperBound, following: row.next)
        if !clock.active {
            switch clock.motion {
            case .pivotRight, .pivotLeft:
                control = .recoil
                let right = clock.motion == .pivotRight
                if clock.time == (right ? 127 : 116) * 4096 {
                    clock.resume(clock.motion, time: (right ? 39 : 50) * 4096)
                }
            case .run:
                if control == .leap { locked = false }
                control = .chase
                phase = 22 * 4096 - 1
                if clock.time == 49 * 4096 {
                    clock.resume(.run, time: 110 * 4096)
                    phase = 4095
                    drive = 1143
                    speed = 0
                } else if clock.time == 60 * 4096 {
                    clock.resume(.run, time: 120 * 4096)
                    phase = 11 * 4096 - 1
                    drive = 121
                    speed = 4915
                }
            default: break
            }
        } else if clock.motion == .startRun || clock.motion == .resumeRun {
            control = .chase
            clock.resume(.run, time: clock.time)
            phase = clock.time - 109 * 4096 - 1
        }
        let goal = 196 * GroanerMovement.signed(previousYaw - yaw).signum()
        let step = delta >> 4
        twist += max(-step, min(step, goal - twist))
        previousYaw = yaw
    }
}
