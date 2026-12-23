import SH1Assets

typealias ScratcherPlayback = EnemyPlayback<ScratcherMotion>
typealias ScratcherTracks = EnemyTracks<ScratcherMotion>

struct ScratcherDriver {
    var control: Int
    var difficulty: CombatDifficulty = .normal
    var speed = 0
    var turned = false
    var fallRate = 0
    var triggered = false
}

extension EnemyPlayback where Motion == ScratcherMotion {
    init(_ motion: Motion, tracks: ScratcherTracks, key: Int? = nil, fraction: Int = 0) {
        let track = tracks[motion]
        self.init(starting: motion,keys: track.keys,loops: track.next == nil,key: key,fraction: fraction)
    }

    // sharedFunc_800D2844_5_s00. Controls 8 and 11 choose the falling
    // rate before movement. Only the story entrance reads the trigger.
    func rate(_ driver: ScratcherDriver, tracks: ScratcherTracks) -> Int {
        let track = tracks[motion]
        func byDifficulty(_ easy: Int, _ normal: Int, _ hard: Int) -> Int {
            switch driver.difficulty {
            case .easy: easy
            case .normal: normal
            case .hard: hard
            }
        }
        if driver.control == 14 && motion.rawValue <= 3 { return driver.triggered ? 39321 : 0 }
        if !active { return motion == .groundStrike ? byDifficulty(8,12,18) << 12 : track.link }
        switch motion {
        case .overheadStrike: return driver.difficulty == .hard ? 26 << 12 : track.rate
        case .groundStrike: return byDifficulty(15,23,34) << 12
        case .groundRecoil: return frame == 173 ? 18432 : 49152
        case .collapse: return frame == 173 ? 12288 : 36864
        case .fallingFront: return (192...193).contains(frame) ? 10240 : 18432
        case .fallingBack, .drop: return driver.fallRate
        case .overheadIdle, .groundIdle:
            return driver.control == 1 ? 4915 : (driver.control == 5 ? 9830 : 14336)
        case .run: return max(8192,(driver.speed * 18022) >> 12)
        case .walk: return driver.turned ? max(36864,driver.speed * 6) : driver.speed * 6
        default: return track.rate
        }
    }

    mutating func advance(delta: Int, driver: ScratcherDriver, tracks: ScratcherTracks) {
        let track = tracks[motion]
        tick(delta: delta,rate: rate(driver,tracks: tracks),keys: track.keys,following: track.next)
    }
}
