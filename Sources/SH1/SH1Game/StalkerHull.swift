import SH1Assets

/// Stalker_CollisionUpdate. It runs after playback and reads the status
/// that playback has just left, so a finished row already shows its link.
struct StalkerHull: Sendable {
    /// First rows of the native keyframe tables, in overlay order.
    private enum Row {
        static let hold = 0, dieBack = 1, dieFront = 10, dieThrown = 17
        static let recoilFront = 24, recoilBehind = 40, crouch = 45, shakenOff = 56
        static let fallBack = 67, fallFront = 80
        static let downBack = 91, downFront = 92, downThrown = 93
        static let stand = 94, grab = 110, swipe = 126, riseBack = 146
        static let riseFront = 168, riseThrown = 197
        static let relapseLow = 215, relapseMiddle = 218, relapseHigh = 230
        static let relapseFrontLow = 235, relapseFrontEntry = 238, relapseFrontHigh = 240
        static let walk = 249
    }

    /// Height of the point that both attacks start from.
    enum Reach: Equatable, Sendable {
        case unchanged
        /// Q12, native Y.
        case fixed(Int)
        /// The aim height of this hull.
        case aim
    }

    private static let swipeReach = -2867

    /// Absent while a pose has no rows. The previous shape stays then.
    let shape: EnemyShape?
    let reach: Reach

    init(_ clock: StalkerClock, assets: StalkerAssets) {
        let rows = clock.playback.active ? Self.active(clock) : Self.linking(clock)
        shape = rows.map { assets.shape($0.x, $0.y, fraction: clock.fraction) }
        guard clock.playback.active else {
            reach = .unchanged
            return
        }

        reach =
            switch clock.playback.motion {
            case .swipe: .fixed(Self.swipeReach)
            case .grabFront, .grabBehind: .aim
            default: .unchanged
            }
    }

    /// The walk's first key, where every fighting Stalker starts.
    static func first(_ assets: StalkerAssets) -> EnemyShape {
        assets.shape(Row.walk, Row.walk, fraction: 0)
    }

    /// A link blends from the pose that it interrupts.
    private static func linking(_ clock: StalkerClock) -> SIMD2<Int>? {
        let origin = clock.origin, entry = clock.entry
        // -1 marks a hit on a Stalker that already lay still.
        let lay = origin == -1
        switch clock.playback.motion {
        case .holdBehind, .holdFront: return [Row.grab + 15, Row.hold]
        case .hitBack: return [lay ? Row.downBack : Row.riseBack, Row.dieBack]
        case .dieBack: return [Row.downBack, Row.dieBack]
        case .deadBack: return [Row.dieBack + 8, Row.dieBack + 8]
        case .hitFront: return [lay ? Row.downFront : Row.riseFront + origin, Row.dieFront]
        case .dieFront: return [Row.downFront, Row.dieFront]
        // Its two siblings rest on the last row, this one on the first.
        case .deadFront: return [Row.dieFront, Row.dieFront]
        case .hitThrown: return [lay ? Row.downThrown : Row.riseThrown + origin, Row.dieThrown]
        case .dieThrown: return [Row.downThrown, Row.dieThrown]
        case .deadThrown: return [Row.dieThrown + 6, Row.dieThrown + 6]
        case .recoilFront: return [Row.recoilFront, Row.recoilFront]
        case .recoilBehind, .buckle: return [Row.recoilBehind, Row.recoilBehind]
        case .shakenOff: return [Row.hold, Row.shakenOff]
        case .letGo: return [Row.hold, Row.shakenOff + 6]
        case .fallBack:
            return entry == 0 ? [Row.fallBack, Row.fallBack] : [Row.recoilFront + origin, Row.fallBack + entry]
        case .fallFront: return fallFront(origin: origin, entry: entry)
        case .downBack: return [Row.downBack, Row.downBack]
        case .downFront: return [Row.downFront, Row.downFront]
        case .downThrown: return [Row.downThrown, Row.downThrown]
        case .stand: return [Row.stand, Row.stand]
        case .grabFront, .grabBehind: return [Row.walk + origin, Row.grab]
        case .riseBack: return [Row.downBack, Row.riseBack]
        case .riseFront: return [Row.downFront, Row.riseFront]
        case .riseThrown: return [Row.downThrown, Row.riseThrown]
        case .swipe: return [Row.walk + origin, Row.swipe + entry]
        case .relapseLow, .relapseLowBehind: return [Row.riseBack - 1 + origin, Row.relapseLow + entry]
        case .relapseMiddle, .relapseMiddleBehind: return [Row.riseBack - 1 + origin, Row.relapseMiddle + entry]
        case .relapseHigh, .relapseHighBehind: return [Row.riseBack - 1 + origin, Row.relapseHigh]
        case .relapseFrontLow: return [Row.riseFront + origin, Row.relapseFrontLow + entry]
        case .relapseFrontHigh:
            return entry >= 2
                ? [Row.riseFront + origin, Row.relapseFrontEntry + entry]
                : [Row.relapseFrontHigh, Row.relapseFrontHigh]
        case .walk:
            switch origin {
            case StalkerClock.afterSwipe: return [Row.riseBack - 1, Row.walk]
            case StalkerClock.afterStand: return [Row.stand + entry, Row.walk]
            default: return nil
            }
        case .finishStride, .sinkThrown: return nil
        }
    }

    /// The entry of this row is a tag for the pose that it interrupts.
    private static func fallFront(origin: Int, entry: Int) -> SIMD2<Int>? {
        switch entry {
        case 83: [Row.crouch, Row.fallFront + 1]
        case 23: [Row.riseBack + origin, Row.fallFront + 1]
        case 25: [Row.riseFront + origin, Row.fallFront + 1]
        case 27: [Row.riseThrown + origin, Row.fallFront + 1]
        default: nil
        }
    }

    private static func active(_ clock: StalkerClock) -> SIMD2<Int>? {
        let frame = clock.playback.frame
        func pair(_ row: Int, from key: Int) -> SIMD2<Int> {
            [row + frame - key, row + frame - key + 1]
        }
        // The last key of a loop blends into its first row.
        func loop(_ row: Int, keys: ClosedRange<Int>) -> SIMD2<Int> {
            [row + frame - keys.lowerBound, frame == keys.upperBound ? row : row + frame - keys.lowerBound + 1]
        }
        switch clock.playback.motion {
        case .holdBehind, .holdFront: return [Row.hold, Row.hold]
        case .dieBack, .hitBack: return pair(Row.dieBack, from: 353)
        case .deadBack: return [Row.dieBack + 8, Row.dieBack + 8]
        case .dieFront, .hitFront: return pair(Row.dieFront, from: 339)
        case .deadFront: return [Row.dieFront, Row.dieFront]
        case .dieThrown, .hitThrown: return pair(Row.dieThrown, from: 346)
        case .deadThrown: return [Row.dieThrown + 6, Row.dieThrown + 6]
        case .recoilFront: return pair(Row.recoilFront, from: 362)
        case .recoilBehind, .buckle: return pair(Row.recoilBehind, from: 378)
        case .shakenOff, .letGo: return pair(Row.shakenOff, from: 96)
        case .fallBack: return pair(Row.fallBack, from: 394)
        case .fallFront: return pair(Row.fallFront, from: 407)
        case .downBack: return [Row.downBack, Row.downBack]
        case .downFront: return [Row.downFront, Row.downFront]
        case .downThrown: return [Row.downThrown, Row.downThrown]
        case .stand: return loop(Row.stand, keys: 427...442)
        case .grabFront, .grabBehind: return pair(Row.grab, from: 461)
        case .riseBack: return pair(Row.riseBack, from: 107)
        case .riseFront: return pair(Row.riseFront, from: 129)
        case .riseThrown: return pair(Row.riseThrown, from: 158)
        case .swipe: return pair(Row.swipe, from: 50)
        case .relapseLow, .relapseLowBehind: return pair(Row.relapseLow, from: 0)
        case .relapseMiddle, .relapseMiddleBehind: return pair(Row.relapseMiddle, from: 9)
        case .relapseHigh, .relapseHighBehind: return pair(Row.relapseHigh, from: 4)
        case .relapseFrontLow: return pair(Row.relapseFrontLow, from: 20)
        case .relapseFrontHigh: return pair(Row.relapseFrontHigh, from: 25)
        // Played backwards, yet still weighted by the forward fraction.
        case .sinkThrown:
            let rows = pair(Row.riseThrown, from: 158)
            return [rows.y, rows.x]
        case .walk, .finishStride: return loop(Row.walk, keys: 477...506)
        }
    }
}
