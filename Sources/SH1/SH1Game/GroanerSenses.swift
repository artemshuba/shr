import SH1Assets

/// How well a Groaner or a Wormhead notices Harry, sharedFunc_800E384C_2_s00. All values are Q12.
struct GroanerSenses {
    /// Multiplies Harry's noise.
    let hearing: Int
    let sight: EnemySight

    init(_ map: GroanerMap, light: EnemyLight) {
        hearing = map.early ? 2457 : 4096
        let (base, reach) =
            switch light {
            case .day: map.early ? (12288, 16384) : (16384, 24576)
            case .lamp: map.early ? (24576, 12288) : (32768, 24576)
            case .dark: map.early ? (4096, 2457) : (6144, 4096)
            }
        sight = EnemySight(base: base, reach: reach, squared: true)
    }

    /// func_80070360 and func_8006FD90. A loud Harry is noticed even behind a wall.
    func detect(distance: Int, turn: Int, noise: Int, wall: @autoclosure () -> Bool) -> Bool {
        if (hearing * noise) >> 12 > distance >> 8 { return true }
        return sight.covers(distance: distance, turn: turn) && !wall()
    }
}
