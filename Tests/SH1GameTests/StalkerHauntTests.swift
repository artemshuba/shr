import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Single updates of the prologue's control state on random input.
///
/// EUR stalker.c and collision/los.c at ae9ba34, compiled for the host as MAP0_S00. The C run draws its input from the
/// same generator in the same order. Stubs: the rays and the camera check answer from the input, and sound is only
/// counted. Rounded sine and arctangent, floored square root.
private struct HauntReplay {
    /// The free ways around the child, one bit for each.
    private struct Rays: PursuitProbe {
        let mask: Int, behindWall: Bool
        private final class Counter { var value = 0 }
        private let ray = Counter()

        init(mask: Int, behindWall: Bool) {
            self.mask = mask
            self.behindWall = behindWall
        }

        func blocked(_ step: SIMD2<Int>) -> Bool {
            defer { ray.value += 1 }
            return (mask >> ray.value) & 1 != 0
        }

        func wall(before player: SIMD2<Int>) -> Bool { behindWall }
    }

    private static let walkKeys = 477...510

    private(set) var check: UInt32 = 0
    /// How often each state followed.
    private(set) var outcomes = [StalkerControl.State: Int]()
    private var seed: UInt32 = 1514

    mutating func step(assets: StalkerAssets) {
        let reach = pick(0...3) != 0 ? 4600 : 60000
        let p = SIMD3(pick(-9000...9000), 0, pick(-9000...9000))
        let harry = p &+ [pick(-reach...reach), 0, pick(-reach...reach)]
        let lead = SIMD2(pick(-600...600), pick(-600...600))
        let yaw =
            pick(0...1) != 0
            ? pick(-2048...2047)
            : GroanerMovement.signed(CombatAngles.angle(harry.x - p.x, harry.z - p.z) + pick(-300...300))
        var stalker = StalkerControl(yaw: yaw, spawn: .relentless, assets: assets)
        let facing = pick(-2048...2047), alive = pick(0...7) != 0
        stalker.speed = pick(0...6000)
        let delta = pick(30...170)
        stalker.wait = pick(0...2) != 0 ? pick(1...12000) : 0
        stalker.heading = pick(-2048...2047)
        var playback = StalkerPlayback(
            starting: .walk, keys: Self.walkKeys, loops: true, key: pick(Self.walkKeys), fraction: pick(0...4095))
        if pick(0...9) == 0 { playback.link(.walk) }
        stalker.clock = StalkerClock(playback)
        let grabbed = pick(0...3) == 0, onScreen = pick(0...1) != 0, behindWall = pick(0...3) == 0
        let mask = pick(0...4095) | (pick(0...5) != 0 ? 0 : 4095)
        var random = CombatRandom(seed: UInt32(pick(0...0xffffff)))

        let view = StalkerView(
            point: harry, yaw: facing, lead: lead, noise: 0, light: .lamp, alive: alive, protected: false,
            held: false, grabbed: grabbed, step: CombatStep(delta: delta, control: delta))
        var cries = 0
        stalker.haunt(
            view, from: p, probe: Rays(mask: mask, behindWall: behindWall), random: &random, onScreen: { onScreen },
            cry: { _, _ in cries += 1 })
        add(stalker, cries: cries, random: random)
    }

    private mutating func add(_ stalker: StalkerControl, cries: Int, random: CombatRandom) {
        let clock = stalker.clock, state = stalker.state
        let row = [
            state.rawValue, clock.playback.motion.rawValue * 2 + (clock.playback.active ? 1 : 0), stalker.speed,
            GroanerMovement.signed(stalker.yaw), stalker.wait, GroanerMovement.signed(stalker.heading),
            stalker.snapping ? 1 : 0,
            state == .swipe || state == .grab ? clock.origin : 0, state == .swipe ? clock.entry : 0,
            stalker.attacking ? 2 : 0, cries, Int(random.seed),
        ]
        for value in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
        outcomes[state, default: 0] += 1
    }

    private mutating func pick(_ range: ClosedRange<Int>) -> Int {
        seed = seed &* 1_103_515_245 &+ 12345
        return range.lowerBound + Int(seed >> 8) % range.count
    }
}

@Test(.needsDisc)
func combatStalkerHaunt() throws {
    let assets = try TestDisc.combatAssets().child
    var replay = HauntReplay()
    for expected: UInt32 in [0x2288_4de8, 0xbc55_16fc, 0xe4fc_a95c, 0x5660_a33c, 0x4b6f_ebff] {
        for _ in 0..<4000 { replay.step(assets: assets) }
        #expect(replay.check == expected)
    }
    #expect(replay.outcomes == [.haunt: 15260, .wander: 2435, .swipe: 1202, .grab: 1103])
}
