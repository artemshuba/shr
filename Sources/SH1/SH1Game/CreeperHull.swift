import SH1Assets

typealias CreeperPlayback = EnemyPlayback<CreeperMotion>

/// Creeper_CollisionUpdate. The walk and death links retain a tag
/// across interruptions. Attack height (field_8) is separate from the
/// centre of the target volume (offsetY).
struct CreeperHull: Sendable {
    var previous = 0
    var shape: EnemyShape
    private(set) var strikeHeight = 0

    init(assets: CreeperAssets) {
        shape = assets.shape(27, 27, fraction: 0)
    }

    mutating func update(_ clock: CreeperPlayback, assets: CreeperAssets) {
        update(
            clock.motion, active: clock.active, frame: clock.frame,
            fraction: clock.active ? clock.time & 4095 : clock.alpha, assets: assets)
    }

    mutating func update(_ motion: CreeperMotion, active: Bool, frame: Int, fraction: Int, assets: CreeperAssets) {
        let pair: (Int, Int)
        switch motion {
        case .recover:
            if active {
                previous = 3
                pair = (frame, frame + 1)
            } else {
                pair = (4, 0)
            }
        case .attack:
            if active { strikeHeight = -655 }
            pair = active ? (4, 4) : (28, 4)
        case .deathFront:
            pair = active ? (5, 5) : (previous == 33 ? 17 : 25, 5)
        case .deadFront:
            pair = (5, 5)
        case .deathBack:
            pair = active ? (6, 6) : (previous == 35 ? 24 : 26, 6)
        case .deadBack:
            pair = (6, 6)
        case .knockedFront, .fatalFront:
            if active {
                let key = frame - 50
                // Hold row 16 for four samples, including the three
                // repeated keys before switching to row 17.
                pair = (7 + min(9, key), key == 12 ? 17 : 7 + min(9, key + 1))
            } else {
                pair = (7, 7)
            }
        case .knockedBack, .fatalBack:
            let index = 18 + frame - 64
            pair = active ? (index, index + 1) : (18, 18)
        case .proneFront:
            pair = (active ? 25 : 17, 25)
        case .proneBack:
            pair = (active ? 26 : 24, 26)
        case .idle:
            if active { previous = 23 }
            pair = (active ? 27 : 29, 27)
        case .windup:
            pair = (active ? 28 : 29, 28)
        case .walk:
            if !active && previous == 23 {
                pair = (27, 29)
            } else if !active && previous == 3 {
                pair = (0, 29)
            } else {
                pair = (29, 29)
            }
        case .recoil, .unused:
            return
        }
        shape = assets.shape(pair.0, pair.1, fraction: fraction)
    }
}
