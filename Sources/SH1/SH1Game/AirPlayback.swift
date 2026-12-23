import SHCore
import SH1Assets

/// The animation's reported key is also used by attacks and sound gates.
/// During a blend, time switches halfway through but the key changes at the end.
struct AirPlayback: Sendable {
    typealias Motion = AirScreamerMotion

    struct Driver {
        var control: Int
        var forward = 0        // signed Q12 m/s
        var turn = 0           // signed turns/s, 4096 per turn
        var fall = 0           // positive down
        var altitude = 0       // distance above the local collision floor
        var dead = false
    }

    private(set) var motion: Motion
    private(set) var active: Bool
    private(set) var time: Int
    private(set) var key: Int
    private(set) var alpha = 0
    private(set) var sample: PoseSample

    init(_ motion: Motion, key: Int? = nil, fraction: Int = 0) {
        let start = key ?? motion.track.keys.lowerBound
        self.motion = motion
        self.key = start
        active = true
        time = (start << 12) + fraction
        sample = PoseSample(frame: start, next: start == motion.track.keys.upperBound && motion.track.next == nil
                            ? motion.track.keys.lowerBound : start + 1, fraction: Float(fraction) / 4096)
    }

    mutating func link(_ next: Motion) {
        motion = next
        active = false
    }

    // sharedFunc_800D76A0 / 800D77D0. Small negative inputs advance
    // forward at the minimum rate. At a tie, turning takes priority.
    private func walk(_ driver: Driver) -> Int {
        let forward = driver.forward * 40, turn = driver.turn * 180
        let rate = abs(forward) > abs(turn) ? forward : turn
        guard rate != 0 else { return 0 }
        return abs(rate) < 20 * 4096 ? 20 * 4096 : rate
    }

    func rate(_ driver: Driver) -> Int {
        let track = motion.track
        let free = driver.control == 1
        switch active ? track.rate : track.link {
        case .fixed(let value): return value
        case .pose:
            // sharedFunc_800D7714
            switch (motion, active) {
            case (.standing, true): return (free ? 15 : 30) << 12
            case (.hover, false): return (free ? 30 : 24) << 12
            case (.glide, false): return (free ? 60 : 40) << 12
            case (.launch, false), (.glideToHover, false): return (free ? 30 : 72) << 12
            case (.launch, true): return (free ? 30 : 40) << 12
            case (.glideToHover, true): return (free ? 20 : 18) << 12
            default: return 10 << 12
            }
        case .movement:
            switch motion {
            case .walk: return walk(driver)
            case .stunned: return key == 96 && driver.dead ? 0 : 5 << 12
            case .hover: return free ? 20 * 4096 - 2 * driver.fall : 24 << 12
            case .glide:
                guard free else { return 40 << 12 }
                return 20 * 4096 + ((abs(driver.forward - 4 * 4096) * 3) >> 1) + ((-driver.fall * 3) >> 1)
            case .land, .hoverFall, .glideFall:
                guard driver.altitude > 0 else { return 20 << 12 }
                let end = motion == .land ? 333 : (motion == .hoverFall ? 189 : 215)
                let numerator = Int32(truncatingIfNeeded: ((end << 12) - time) << 12)
                let slope = Int(numerator) / driver.altitude
                return min(30 << 12, max(1228, (driver.fall * slope) >> 12))
            default: return 10 << 12
            }
        }
    }

    mutating func advance(delta: Int, driver: Driver) {
        if active {
            switch motion {
            case .standing, .biteStart, .biteEnd:
                if walk(driver) != 0 { link(.walk) }
            case .walk:
                if walk(driver) == 0 { link(.standing) }
            default: break
            }
        }
        let track = motion.track
        let start = track.keys.lowerBound, end = track.keys.upperBound
        let step = (rate(driver) * delta) >> 12
        if !active {
            alpha += step
            time = (alpha >= 2048 ? start : key) << 12
            if alpha >= 4096 {
                key = start
                active = true
                alpha = 0
            }
            sample = PoseSample(frame: key, next: start, fraction: Float(alpha) / 4096)
            return
        }

        time += step
        let next: Int
        if let following = track.next {
            if step != 0 && (time >= end << 12 || time <= start << 12) {
                time = min(end << 12, max(start << 12, time))
                link(following)
            }
            key = time >> 12
            next = key + 1
        } else {
            let span = track.keys.count << 12
            let offset = (time - (start << 12)) % span
            time = (start << 12) + (offset < 0 ? offset + span : offset)
            key = time >> 12
            next = key == end ? start : key + 1
        }
        alpha = 0
        sample = PoseSample(frame: key, next: next, fraction: Float(time & 4095) / 4096)
    }
}
