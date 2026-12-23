import SHCore
import SH1Assets

typealias AirPlayback = EnemyPlayback<AirScreamerMotion>

extension EnemyPlayback where Motion == AirScreamerMotion {
    struct Driver {
        var control: Int
        var forward = 0        // signed Q12 m/s
        var turn = 0           // signed turns/s, 4096 per turn
        var fall = 0           // positive down
        var altitude = 0       // distance above the local collision floor
        var dead = false
    }

    init(_ motion: Motion, key: Int? = nil, fraction: Int = 0) {
        let track = motion.track
        self.init(starting: motion, keys: track.keys, loops: track.next == nil, key: key, fraction: fraction)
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
        tick(delta: delta,rate: rate(driver),keys: track.keys,following: track.next)
    }
}
