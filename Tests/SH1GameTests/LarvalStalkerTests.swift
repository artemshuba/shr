import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// One Larval Stalker from its spawn on. Times are Q12 seconds, distances and speeds native Q12.
///
/// EUR larval_stalker.c with chara/anim.c, collision/los.c, Chara_MovementUpdate1, Chara_CollisionShapeOffsetsUpdate
/// and Collision_CharaCollisionSet at ae9ba34, compiled for the host as MAP1_S00 with its animation and collision
/// rows. It starts at the origin after LarvalStalker_Init. The number of the case plus 1514 is the seed. Every value
/// that the update leaves goes into the checksum, down to the state of the generator. Stubs: flat ground at zero, one
/// wall across Z that stops rays and, 500 units before it, the enemy. Rounded sine and arctangent, floored square root.
///
/// Terms with g_DeltaTime run on every tick. The PAL poll gates the rolls with a fixed chance, the turn next to Harry
/// that follows one of them, and the question whether it got anywhere. At 25 Hz these edits change nothing.
///
/// The reference never leaves CharaCollisionState_Ignore and never enters controls 5 and 10–13.
struct LarvalStalkerReplay {
    static let cases = [
        Self(player: [0, 60000]),
        Self(player: [0, 9000]),
        Self(light: .lamp, player: [0, 14000]),
        Self(light: .dark, player: [0, 3000]),
        Self(player: [0, 20000], walk: [0, -6000], pace: 6000, moves: 8000..<20000),
        Self(player: [0, 9000], walk: [0, -1500], pace: 9000, moves: 30000..<200000),
        Self(yaw: 2048, player: [0, 9000]),
        Self(player: [0, 9000], wall: 4000),
        Self(light: .lamp, player: [0, 6000], walk: [0, -500], pace: 8000, moves: 10000..<60000, wall: -3000),
        Self(light: .lamp, yaw: 1024, player: [3000, 6000], held: 0..<100000),
        Self(light: .lamp, player: [0, 12000], held: 30000..<60000),
        Self(player: [0, 1000], tenths: 900),
        Self(player: [0, 6000], walk: [0, 200], pace: 2100, moves: 0..<240000, tenths: 900),
        Self(light: .lamp, player: [0, 40000], wall: 2000),
        Self(
            yaw: 512, player: [2000, 7000], walk: [1000, 1000], pace: 9000, moves: 6000..<40000, wall: 5000,
            height: 4096),
        Self(light: .dark, player: [0, 5000], walk: [0, -1000], pace: 7000, moves: 0..<12000),
        Self(player: [0, 16000], walk: [0, -3000], pace: 15000, moves: 60000..<80000, tenths: 900),
        Self(light: .lamp, player: [0, 30000], tenths: 900),
        Self(light: .lamp, player: [0, 9000], walk: [0, 4000], pace: 4000, moves: 36000..<100000, tenths: 900),
        Self(
            player: [0, 8000], walk: [0, -400], pace: 20000, moves: 30000..<400000, held: 60000..<90000, tenths: 900),
    ]

    /// How far from the wall the body stops.
    private static let margin = 500

    var light = EnemyLight.day
    var yaw = 0
    var player: SIMD2<Int>
    /// His way in a second while he moves, and the pace that he reports then.
    var walk = SIMD2<Int>.zero
    var pace = 0
    var moves = 0..<0
    /// A Stalker holds him.
    var held = 0..<0
    var wall: Int?
    /// It starts this high above the ground.
    var height = 0
    /// Length of the run in tenths of a second.
    var tenths = 600

    /// Lights, sides, paces and walls in different rhythms.
    static func grid(_ n: Int) -> Self {
        let pace = n % 4 * 4000, start = n % 7 * 8000
        return Self(
            light: [.day, .lamp, .dark][n % 3], yaw: (n * 640) & 4095,
            player: [((n * 1337) & 16383) - 8192, n * 911 % 24000 - 8000],
            walk: [0, n % 5 == 2 ? -pace : pace / 3], pace: pace, moves: start..<(start + 60000),
            held: n % 6 == 1 ? 20000..<60000 : 0..<0, wall: n % 5 == 4 ? 3000 : nil, height: n % 9 == 3 ? 4096 : 0,
            tenths: 400)
    }

    func run(seed: Int, hz: Int, assets: LarvalStalkerAssets, tally: inout LarvalStalkerTally) {
        var random = CombatRandom(seed: UInt32(seed))
        var larva = LarvalStalker(at: [0, -height, 0], yaw: yaw, player: [player.x, 0, player.y], assets: assets)
        var phase = 0
        for tick in 0..<(hz * tenths / 10) where larva.healthQ12 >= 0 {
            let now = tick * 4096 / hz, dt = (tick + 1) * 4096 / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }

            let time = min(max(now, moves.lowerBound), moves.upperBound) - moves.lowerBound
            let harry = SIMD3(player.x + (walk.x * time) >> 12, 0, player.y + (walk.y * time) >> 12)
            let view = LarvalStalkerView(
                point: harry, pace: moves.contains(now) ? pace : 0, radius: 1228, light: light,
                held: held.contains(now), step: CombatStep(delta: dt, control: poll ? 164 : 0))

            let p = larva.positionQ12
            // Its rays ignore Harry, so the probe looks for him elsewhere.
            let probe = WallProbe(
                walls: wall.map { [($0, -6000...20000)] } ?? [], from: [p.x, p.z], player: [1 << 28, 1 << 28])
            let cry = larva.advance(
                view,
                in: .init(
                    probe: probe, hidden: { probe.crosses([harry.x - p.x, harry.z - p.z]) },
                    move: { stop($0, at: p) }),
                random: &random)
            tally.add(larva, cry: cry, seed: random.seed)
        }
        if larva.healthQ12 < 0 { tally.ended += 1 }
    }

    private func stop(_ offset: SIMD3<Int>, at p: SIMD3<Int>) -> CombatMove {
        var move = CombatMove(offset: offset, height: 0, material: 1)
        if let wall {
            let start = abs(p.z - wall), end = abs(p.z + offset.z - wall)
            if end < Self.margin && end < start { move.offset = [0, offset.y, 0] }
        }
        return move
    }
}

struct LarvalStalkerTally {
    private(set) var check: UInt32 = 0
    private(set) var updates = 0
    var ended = 0
    private(set) var states: Set<LarvalStalkerControl.State> = []

    mutating func add(_ larva: LarvalStalker, cry: SIMD3<Int>?, seed: UInt32) {
        let sound = cry.map { [1429, 128, $0.x, $0.y, $0.z] } ?? []
        for value in sound + controlRow(larva) + bodyRow(larva) + [Int(seed)] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: value)
        }
        updates += 1
        states.insert(larva.control.state)
    }

    mutating func restart() -> UInt32 {
        defer { check = 0 }
        return check
    }

    private func controlRow(_ larva: LarvalStalker) -> [Int] {
        let control = larva.control, playback = control.playback, p = larva.positionQ12
        return [
            control.state.rawValue, playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time,
            playback.alpha, playback.key, control.yaw, p.x, p.y, p.z, control.speed, control.fallSpeed,
            control.wait, control.flight, control.fatigue, control.courage, control.avoiding ? 8 : 0,
            control.target.x, control.target.y, control.heading, larva.rest, larva.healthQ12,
        ]
    }

    private func bodyRow(_ larva: LarvalStalker) -> [Int] {
        let shape = larva.shape, q = GroanerMovement.q, sine = CombatAngles.sine(larva.shapeYaw)
        let cosine = CombatAngles.sine(larva.shapeYaw + 1024)
        // Chara_CollisionShapeOffsetsUpdate
        func turned(_ offset: SIMD2<Float>) -> [Int] {
            let x = q(offset.x), z = q(offset.y)
            return [(x * cosine + z * sine) >> 12, (-x * sine + z * cosine) >> 12]
        }
        return [
            -q(shape.top), -q(shape.floor), -q(shape.bottom), -q(shape.aim), q(shape.outerRadius), q(shape.radius),
        ] + turned(shape.offset) + turned(shape.cylinder)
    }
}

@Test(.needsDisc, arguments: [25, 120])
func combatLarvalStalker(hz: Int) throws {
    let expected: [Int: [UInt32]] = [
        25: [
            0x50689cb1, 0x19d1a56f, 0xb6dff761, 0x062f6451, 0xaa20d114, 0xf5d3228a, 0x3233fe9c, 0x7e63ad84,
            0xee16457e, 0x098d73f2, 0x3707c005, 0x2fc85eb6, 0x9913111c, 0xa0a68f4f, 0x9ad32f8f, 0x0c76a876,
            0x3e2e7b11, 0xf3d96148, 0x6f84dcb6, 0xcacef92a,
        ],
        120: [
            0xd2ef5d60, 0xfd70ca78, 0x680c1753, 0xc64918b5, 0x4bf27dc8, 0xb4f4e511, 0x9cfe1a7e, 0xed46d606,
            0x524ab480, 0x652dc8dd, 0x92bd3260, 0xa090d255, 0xdc14bdb1, 0xd420b8ce, 0x1c765545, 0x4d14c5e0,
            0x0e4c3a4a, 0xb3389f30, 0xc47de1be, 0x84fe774b,
        ],
    ]
    let checks = try #require(expected[hz]), assets = try LarvalStalkerAssets(TestDisc.library())
    #expect(checks.count == LarvalStalkerReplay.cases.count)

    var tally = LarvalStalkerTally()
    for (i, q) in LarvalStalkerReplay.cases.enumerated() {
        q.run(seed: 1514 + i, hz: hz, assets: assets, tally: &tally)
        #expect(tally.restart() == checks[i], "Path \(i)")
    }
    #expect(tally.states.count == 8 && tally.updates == [25: 28332, 120: 118678][hz])
}

/// Thirty spawns each, so that the parts run side by side.
@Test(.needsDisc, arguments: [25, 120], 0..<8)
func combatLarvalStalkerGrid(hz: Int, part: Int) throws {
    let expected: [Int: [UInt32]] = [
        25: [
            0x30a4a8f1, 0x5007aee9, 0xaa7273c8, 0x0b8cbabf, 0x05f90c69, 0xeeb659fd, 0x8d7bffc3, 0x618b40c6,
        ],
        120: [
            0x6183cd28, 0xeb09412f, 0x87c8d5cc, 0xa8eef46f, 0xc22a18df, 0x2adffdfd, 0xb362d518, 0x8003bdb2,
        ],
    ]
    let assets = try LarvalStalkerAssets(TestDisc.library())
    var tally = LarvalStalkerTally()
    for n in (part * 30)..<(part * 30 + 30) {
        LarvalStalkerReplay.grid(n).run(seed: 1514 + n, hz: hz, assets: assets, tally: &tally)
    }
    #expect(tally.check == expected[hz]?[part])
}
