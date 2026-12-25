import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The Twinfeeler on open ground against a Harry who walks as he is told and shoots by the clock. Times are Q12
/// seconds, distances native Q12 on the map.
///
/// EUR twinfeeler.c with unk_m3s03.c, chara/combat.c, chara/anim.c and chara/utils.c, and the tables of MAP4_S03.BIN and
/// WRM.ANM at ae9ba34, compiled for the host. func_800D4000 has just let the larva go. The number of the case plus 1514
/// is the seed. Every value that an update leaves goes into the checksum: animation, way, health, the volume that
/// weapons hit, the four bodies, the blow with its shove, every sound, the acid with its aim, all puffs of dust cell by
/// cell, all marks on the floor, and the state of the generator. Stubs: ground that stops nobody, one wall for the ray
/// of the dying larva, one side without a floor, the same light everywhere. The colors of the dust draw no random
/// numbers. Rounded sine and arctangent, floored square root.
struct TwinfeelerReplay {
    static let cases = [
        Self(player: [491520, 579584]),
        Self(player: [491520, 579584], shot: 20000, period: 3000, damage: 100),
        Self(
            player: [480000, 570000], walk: [6000, 0], until: 8000, yaw: 1024, speed: 6000, heading: 1024, shot: 9000,
            period: 5000, damage: 300, push: [3000, -2000]),
        Self(
            player: [500000, 590000], walk: [0, -5000], until: 6000, yaw: 2048, speed: 5000, heading: 2048, shot: 18000,
            period: 9000, damage: 1000, push: [-4000, 1000]),
        Self(
            player: [520000, 575000], yaw: 3000, shot: 24000, period: 4000, damage: 3000, push: [0, 5000], wall: 588000,
            tenths: 700),
        Self(
            player: [470000, 565000], yaw: 700, shot: 30000, period: 2500, damage: 700, push: [1000, 1000], dies: 40000),
        Self(player: [484000, 575000], yaw: 2048, ledge: 540000),
        Self(
            player: [484000, 575000], walk: [2000, 2000], until: 9000, yaw: 2560, speed: 9000, heading: 512,
            shot: 15000, period: 1200, damage: 60, push: [700, -700], ledge: 500000),
    ]
    /// The reference run at 25 Hz, one checksum for each case and one for each part of the grid.
    static let expected: [UInt32] = [
        0x9414_fb44, 0xf1b8_7d47, 0xd6ae_c926, 0xfffe_a207, 0xeac4_0f50, 0xec36_71fb, 0x2e04_262d, 0x61be_5364,
    ]
    static let expectedGrid: [UInt32] = [
        0x6628_b86e, 0xdc94_5f0c, 0xab5a_15ad, 0x1b9b_9143, 0xaddb_bd9a, 0xae59_c1ee, 0xe17c_3040, 0x2cb1_bee7,
    ]

    var start = SIMD2(491520, 579584)
    var player: SIMD2<Int>
    /// His way in a second, and when he turns back.
    var walk = SIMD2<Int>.zero
    var until = 0
    /// Where he looks, and how fast and which way the larva takes him to go.
    var yaw = 0, speed = 0, heading = 0
    /// When the first shot hits, and how long he takes for the next.
    var shot = 0, period = 0
    var damage = 0
    var push = SIMD2<Int>.zero
    /// A wall across Z that the dying larva sees.
    var wall: Int?
    /// There is no floor on the near side of this X.
    var ledge: Int?
    var dies = Int.max
    /// Length of the run in tenths of a second.
    var tenths = 900

    /// Places, paces and shots in different rhythms.
    static func grid(_ n: Int) -> Self {
        Self(
            start: [120 * 4096, 141 * 4096],
            player: [114 * 4096 + n * 9110 % 65536, 136 * 4096 + n * 5337 % 40960],
            walk: [(n % 5 - 2) * 3000, (n % 3 - 1) * 2500], until: 4000 + n % 7 * 4000, yaw: n * 577 & 4095,
            speed: n % 4 * 3500, heading: n * 911 & 4095, shot: 9000 + n % 11 * 3000,
            period: n % 6 == 5 ? 0 : 2000 + n % 9 * 1700, damage: 40 + n % 8 * 60,
            push: [n % 5 * 900 - 1800, n % 7 * 700 - 2100], wall: n % 7 == 4 ? 143 * 4096 : nil,
            ledge: n % 9 == 5 ? 121 * 4096 : nil, dies: n % 13 == 6 ? 90000 : .max, tenths: 500)
    }

    func run(seed: Int, assets: TwinfeelerAssets, collision: TownCollision, tally: inout TwinfeelerTally) {
        var boss = Twinfeeler(before: [start.x, 0, start.y], assets: assets)
        var random = CombatRandom(seed: UInt32(seed)), next = shot
        let hz = 25
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, delta = (tick + 1) * 4096 / hz - now
            let time = until == 0 ? 0 : until - abs(now % (2 * until) - until)
            let harry = SIMD3(player.x + (walk.x * time) >> 12, 0, player.y + (walk.y * time) >> 12)
            if period > 0 && now >= next {
                boss.hit(damage << 12, impulse: [push.x, 0, push.y])
                next += period
            }

            let view = TwinfeelerView(
                step: CombatStep(delta: delta, control: delta, gravity: (delta * 40141) >> 12),
                harry: TwinfeelerView.Harry(
                    position: harry, yaw: yaw, speed: speed, heading: heading, isDead: now >= dies),
                floor: { point in ledge.map { point.x < $0 } == true ? -8192 : 0 }, wall: wallAhead)
            let events = boss.advance(
                view, in: Twinfeeler.Surroundings(collision: collision, obstacles: []), random: &random)
            let impact = boss.ram(.harry(CombatSpace.world(harry)), collision: collision)
            let blow = impact.map {
                EnemyStrike(attack: Twinfeeler.headButt, point: $0.contacts[0].point, sound: .beak)
                    .damage(random: &random)
            }
            boss.dig(view, random: &random)
            tally.add(
                boss, blow: blow ?? 0, push: impact.map { CombatSpace.native($0.impulse) } ?? .zero, events: events,
                seed: random.seed)
        }
    }

    private func wallAhead(from point: SIMD3<Int>, yaw: Int) -> Int? {
        let way = CombatAngles.sine(yaw + 1024)
        guard let wall, wall > point.z, way > 0, wall - point.z <= way else { return nil }

        return (wall - point.z) * 4096 / way
    }
}

/// The checksum of a run and what has happened in it.
struct TwinfeelerTally {
    private(set) var check: UInt32 = 0
    private(set) var updates = 0, hits = 0, spits = 0
    private(set) var motions: Set<TwinfeelerMotion> = []

    private static func values(_ ground: TwinfeelerGround) -> [Int] {
        var values = [Int]()
        for column in ground.columns {
            values += [column.isFree ? 0 : 1, column.isVisible ? 1 : 0]
            guard !column.isFree || column.isVisible else { continue }

            var cells: UInt32 = 0
            for line in 0..<DustColumn.height {
                for cell in 0..<DustColumn.width {
                    cells = cells &* 31 &+ UInt32(column.density(line: line, cell: cell))
                }
            }
            let place = Self.native(column.point)
            values += [column.strength, place.x, place.y, place.z, Int(Int32(bitPattern: cells))]
        }
        for mark in ground.scratches {
            values.append(mark.isVisible ? 1 : 0)
            guard mark.isVisible else { continue }

            values += [mark.strength, Self.native(mark.point).x, Self.native(mark.point).z]
        }
        return values
    }

    /// Q8, as the original keeps it.
    private static func native(_ point: SIMD3<Float>) -> SIMD3<Int> {
        SIMD3<Int>(point * [256, -256, -256], rounding: .toNearestOrAwayFromZero)
    }

    private static func values(_ events: [TwinfeelerEvent]) -> [Int] {
        events.flatMap { event in
            switch event {
            case .play(let cue): [cue.rawValue, 255]
            case .stop(let cue): [-cue.rawValue]
            case .spit(let from, let to): [62, from.x, from.y, from.z, to.x, to.y, to.z]
            }
        }
    }

    mutating func add(
        _ boss: Twinfeeler, blow: Int, push: SIMD3<Int>, events: [TwinfeelerEvent], seed: UInt32
    ) {
        let control = boss.control, playback = control.playback, hull = boss.hull, p = boss.positionQ12
        var values = [
            control.state.rawValue, playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time,
            playback.alpha, playback.key, control.yaw, p.x, p.y, p.z, control.speed, control.health,
            control.isDying ? 1 : 0,
        ]
        values += [hull.top, hull.floor, hull.height, hull.aim, hull.outer, hull.inner, hull.offset.x, hull.offset.y]
        values += [blow, push.x, push.y, push.z]
        for limb in hull.limbs {
            values += [
                GroanerMovement.q(limb.point.x), -GroanerMovement.q(limb.point.y), -GroanerMovement.q(limb.top),
                -GroanerMovement.q(limb.bottom),
            ]
        }
        values += Self.values(boss.ground) + Self.values(events)
        for mark in boss.ground.holes where mark.isVisible { values += [1001, mark.strength, mark.size] }
        for mark in boss.ground.dirt where mark.isVisible { values += [1002, mark.strength, mark.size] }
        for value in values { mix(UInt32(truncatingIfNeeded: value)) }
        mix(seed)

        updates += 1
        hits += blow > 0 ? 1 : 0
        spits += events.count { if case .spit = $0 { true } else { false } }
        motions.insert(playback.motion)
    }

    mutating func restart() -> UInt32 {
        defer { check = 0 }
        return check
    }

    private mutating func mix(_ value: UInt32) { check = check &* 31 &+ value }
}

@Test(.needsDisc, arguments: TwinfeelerReplay.cases.indices)
func combatTwinfeeler(_ n: Int) throws {
    var tally = TwinfeelerTally()
    try TwinfeelerReplay.cases[n].run(
        seed: 1514 + n, assets: TestDisc.combatAssets().twinfeeler, collision: combatStreet(around: [120, -140]),
        tally: &tally)
    #expect(tally.check == TwinfeelerReplay.expected[n])
}

@Test(.needsDisc, arguments: TwinfeelerReplay.expectedGrid.indices)
func combatTwinfeelerGrid(_ part: Int) throws {
    let assets = try TestDisc.combatAssets().twinfeeler, street = try combatStreet(around: [120, -140])
    var tally = TwinfeelerTally()
    for n in (part * 20)..<(part * 20 + 20) {
        TwinfeelerReplay.grid(n).run(seed: 1514 + n, assets: assets, collision: street, tally: &tally)
    }
    #expect(tally.check == TwinfeelerReplay.expectedGrid[part])
}
