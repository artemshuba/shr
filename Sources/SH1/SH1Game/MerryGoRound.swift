import SH1Assets

/// The merry-go-round where Harry fights Cybil, func_800E636C. It turns under them while she rides a horse, and after
/// she has thrown her pistol away.
struct MerryGoRound: Sendable {
    /// What Cybil makes it do.
    enum Drive {
        case stops
        /// She rides it.
        case turns
        /// She has no pistol any more.
        case races
        /// She is dead after that.
        case runsDown
    }

    /// Its middle on the map, native Q12 X and Z.
    static let center = SIMD2(81920, 409_600)
    /// Where it is heard from, 1 m under the floor.
    static let motor = SIMD3(81920, 4096, 409_600)
    /// What it gains or loses on a frame of the original, 4096 units a turn and second.
    private static let gain = 50
    private static let rideSpeed = -227, raceSpeed = -455, idleTurn = -122
    /// Harry stumbles when the floor starts or stops under him while he goes faster than this, 3 m/s.
    private static let safeSpeed = 12288
    /// The horses rise and fall four times a turn, by a fifth of a metre.
    private static let waves = 4, height = 5
    private static let outerHorses = 6

    /// D_800EBA30
    private(set) var speed = 0
    /// D_800ED5B6
    private(set) var angle = 0
    /// D_800ED5B4, how fast it turns by itself, 4096 units a turn and second. It makes no sound then.
    private(set) var idleSpeed = 0
    private var meter = PollMeter()

    /// Its sound, which is as loud and as high as it is fast. Q8
    var hum: Int { abs(speed) >> 2 }

    mutating func advance(_ step: CombatStep, drive: Drive, harrySpeed: Int) -> [MonsterCybilEvent] {
        meter.advance(step)
        angle = (angle + meter.amount(speed) + meter.amount(idleSpeed)) & 4095
        guard step.control > 0 else { return [] }

        let last = speed, change = drive == .turns || drive == .races ? -Self.gain : Self.gain
        let limit = drive == .races || drive == .runsDown ? Self.raceSpeed : Self.rideSpeed
        speed = min(max(speed + change, limit), 0)

        let trips = harrySpeed > Self.safeSpeed ? [MonsterCybilEvent.trip] : []
        switch drive {
        case .races: return last == 0 ? [.turns(true)] : []
        case .turns: return last == 0 ? trips + [.turns(true)] : []
        case .stops: return last < 0 && speed == 0 ? trips + [.turns(false)] : []
        case .runsDown: return []
        }
    }

    /// The scene of Cybil's death finds it as it was before the fight.
    mutating func reset() {
        speed = 0
        angle = 0
    }

    /// The second half of Cybil's rescue sets it going, and nothing stops it again.
    mutating func idle() { idleSpeed = Self.idleTurn }

    /// It stands at an angle that somebody else has turned it to.
    mutating func align(to angle: Int) {
        speed = 0
        self.angle = angle & 4095
    }

    /// How high a horse is, native Q12.
    func height(ofHorse index: Int) -> Int {
        let isOuter = index < Self.outerHorses
        let phase = isOuter ? 4096 * index / 3 : 4096 * index / 2 + 2048
        return (-4096 - CombatAngles.sine(angle * Self.waves + phase)) / Self.height
    }
}
