import SH1Assets

/// How a Hanged Scratcher begins: the `stateStep` that HangedScratcher_Init reads.
enum ScratcherSpawn: Int, CaseIterable, Sendable {
    /// On the ceiling. It hears Harry from far away.
    case overheadIdle = 3
    case groundIdle = 6
    /// On the floor. It has to see Harry first.
    case groundPatrol = 7
    /// On the ceiling. Harry has to come right under it.
    case overheadWait = 9
    /// On the floor, but it holds still at first. The scene with the exit key leaves them so.
    case groundPause = 17
    /// They come out of the wall, out of the water and down from the ceiling once a scene lets them.
    case fromWall, fromWater, fromCeiling

    /// Step 14 does the same as 7.
    private static let otherPatrol = 14
    /// How long ``groundPause`` lasts, Q12 seconds. Q12(1.2).
    private static let pause = 4915

    var control: ScratcherState {
        switch self {
        case .overheadIdle: .overheadIdle
        case .overheadWait: .overheadWait
        case .groundIdle, .groundPause: .groundIdle
        case .groundPatrol: .groundPatrol
        case .fromWall, .fromWater, .fromCeiling: .triggeredEntry
        }
    }

    var motion: ScratcherMotion {
        switch self {
        case .overheadIdle, .overheadWait: .overheadIdle
        case .groundIdle, .groundPause, .groundPatrol: .groundIdle
        case .fromWall: .wall
        case .fromWater: .water
        case .fromCeiling: .ceiling
        }
    }

    /// The clip of ``fromCeiling`` begins at the floor, as those of the others do.
    var isOverhead: Bool { self == .overheadIdle || self == .overheadWait }

    var timer: Int { self == .groundPause ? Self.pause : 0 }

    init?(step: Int) { self.init(rawValue: step == Self.otherPatrol ? Self.groundPatrol.rawValue : step) }
}
