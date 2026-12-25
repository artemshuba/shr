import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The Floatstinger over an empty roof against a Harry who walks as he is told and shoots by the clock. Times are Q12
/// seconds, distances native Q12 on the map.
///
/// EUR floatstinger.c with chara/combat.c, chara/anim.c and chara/utils.c, and the tables of MAP4_S05.BIN and MTH.ANM at
/// ae9ba34, compiled for the host. Floatstinger_Init has just run with step 4, as the scene before the fight leaves it.
/// The number of the case plus 1514 is the seed. Every value that an update leaves goes into the checksum: state,
/// animation, turn, way and height, both speeds, health, anger, the rate of the wings, the volume that weapons hit, the
/// blow with its shove, the head and the last joint of a wing, every sound with its place, the acid with its aim, and the
/// state of the generator. Stubs: air that stops nobody, one wall and Harry for the rays. Rounded sine and arctangent.
struct FloatstingerReplay {
    static let cases = [
        Self(player: [-491520, 8192, 446464], yaw: 1024),
        Self(player: [-491520, 8192, 446464], yaw: 1024, shot: 8000, period: 3000, damage: 100),
        Self(
            .hard, player: [-481280, -4096, 409600], walk: [3000, 4000], until: 3000, shot: 9000, period: 2500,
            damage: 120),
        Self(.easy, player: [-493568, 3000, 401408], shot: 12000, period: 4000, damage: 300, falls: 8192),
        Self(
            player: [-495616, 8192, 430080], walk: [6000, 0], until: 6000, yaw: 2048, shot: 20000, period: 1200,
            damage: 60),
        Self(
            .hard, player: [-487424, 8192, 442368], walk: [-4000, 3000], until: 4000, yaw: 3000, shot: 16000,
            period: 5000, damage: 700, wall: Wall(z: 430080, x: -512000 ... -483328)),
        Self(
            player: [-491520, 8192, 434176], walk: [2000, 0], until: 9000, climb: -900, yaw: 700, shot: 20000,
            period: 2200, damage: 250, held: 3),
        Self(
            .easy, player: [-487424, 8192, 450560], walk: [0, -5000], until: 8000, yaw: 2560, shot: 30000, period: 1700,
            damage: 90, dies: 40000),
    ]
    /// The reference run at 25 Hz, one checksum for each case and one for each part of the grid.
    static let expected: [UInt32] = [
        0xcd49_bef4, 0xcbaf_b09e, 0xf40f_a983, 0x2974_10b8, 0x4254_6f18, 0xd7db_a216, 0x0b79_9a46, 0x16dc_fec9,
    ]
    static let expectedGrid: [UInt32] = [
        0x4dcd_2cbf, 0xb73c_507a, 0x61d5_8f41, 0x4e42_54bd, 0xcd8d_1630, 0x5007_32b1, 0xe50d_ee54, 0xc563_042a,
    ]

    struct Wall {
        let z: Int
        let x: ClosedRange<Int>
    }

    var difficulty = CombatDifficulty.normal
    var player: SIMD3<Int>
    /// His way in a second, X and Z, and when he turns back.
    var walk = SIMD2<Int>.zero
    var until = 0
    /// How fast he climbs, down is positive.
    var climb = 0
    var yaw = 0
    /// When the first shot hits, and how long he takes for the next.
    var shot = 0, period = 0
    var damage = 0
    var wall: Wall?
    /// From this second of every eight on something holds him.
    var held = 0
    var dies = Int.max
    /// How long after the last hit the scene lets the moth fall.
    var falls = 14336
    /// Length of the run in tenths of a second.
    var tenths = 900

    init(
        _ difficulty: CombatDifficulty = .normal, player: SIMD3<Int>, walk: SIMD2<Int> = .zero, until: Int = 0,
        climb: Int = 0, yaw: Int = 0, shot: Int = 0, period: Int = 0, damage: Int = 0, wall: Wall? = nil,
        held: Int = 0, dies: Int = .max, falls: Int = 14336, tenths: Int = 900
    ) {
        self.difficulty = difficulty
        self.player = player
        self.walk = walk
        self.until = until
        self.climb = climb
        self.yaw = yaw
        self.shot = shot
        self.period = period
        self.damage = damage
        self.wall = wall
        self.held = held
        self.dies = dies
        self.falls = falls
        self.tenths = tenths
    }

    /// Harry on the floor, on the ledge and at its edge, at different paces and with shots in different rhythms.
    static func grid(_ n: Int) -> Self {
        let isUp = n % 4 == 1, isAside = n % 8 == 3
        let x = isAside ? -120 * 4096 - 2000 : (isUp ? -119 : -122) * 4096 + n * 9110 % (isUp ? 12288 : 24576)
        let z = isAside ? 98 * 4096 : (isUp ? 97 : 104) * 4096 + n * 5337 % 20480
        return Self(
            [.easy, .normal, .hard][n % 3], player: [x, isUp ? -4096 : isAside ? n * 911 % 8192 : 8192, z],
            walk: [isAside ? 0 : (n % 5 - 2) * 2000, (n % 3 - 1) * 2500], until: 4000 + n % 7 * 4000,
            climb: isUp || isAside ? 0 : n % 6 == 2 ? -700 : 0, yaw: n * 577 & 4095, shot: 6000 + n % 11 * 3000,
            period: n % 6 == 5 ? 0 : 1500 + n % 9 * 1700, damage: 40 + n % 8 * 60,
            wall: n % 7 == 4 ? Wall(z: 105 * 4096, x: -125 * 4096 ... -118 * 4096) : nil,
            held: n % 5 == 2 ? 1 + n % 7 : 0, dies: n % 13 == 6 ? 90000 : .max, tenths: 600)
    }

    func run(seed: Int, assets: FloatstingerAssets, collision: TownCollision, tally: inout FloatstingerTally) {
        var boss = Floatstinger(difficulty: difficulty, assets: assets)
        var random = CombatRandom(seed: UInt32(seed)), next = shot, fall: Int?
        let hz = 25
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, delta = (tick + 1) * 4096 / hz - now
            let time = until == 0 ? 0 : until - abs(now % (2 * until) - until)
            let harry = player &+ [(walk.x * time) >> 12, (climb * time) >> 12, (walk.y * time) >> 12]
            if boss.control.state == .die && fall == nil { fall = now + falls }
            if let fall, now >= fall { boss.fall() }
            if period > 0 && now >= next {
                boss.hit(damage << 12)
                next += period
            }

            let view = FloatstingerView(
                step: CombatStep(delta: delta, control: delta, gravity: (delta * 40141) >> 12),
                harry: FloatstingerView.Harry(
                    position: harry, box: .zero, isVulnerable: held == 0 || now / 4096 % 8 < held, isDead: now >= dies),
                difficulty: difficulty, move: { $2 }, isBlocked: { isBlocked(from: $0, along: $1, harry: harry) })
            let impact = boss.advance(
                view, target: view.harry.isDead ? nil : .harry(CombatSpace.world(harry)), collision: collision,
                random: &random)
            let blow = impact.map {
                EnemyStrike(attack: Floatstinger.sting, point: $0.contacts[0].point, sound: .bite)
                    .damage(random: &random)
            }
            tally.add(
                boss, blow: blow ?? 0, push: impact.map { CombatSpace.native($0.impulse) } ?? .zero, seed: random.seed)
        }
    }

    private func isBlocked(from point: SIMD3<Int>, along way: SIMD3<Int>, harry: SIMD3<Int>) -> Bool {
        if let wall, (point.z < wall.z) != (point.z + way.z < wall.z),
            wall.x.contains(point.x + way.x * (wall.z - point.z) / way.z)
        {
            return true
        }

        let x = point.x + way.x - harry.x, z = point.z + way.z - harry.z
        return x * x + z * z < 1228 * 1228
    }
}

/// The checksum of a run and what has happened in it.
struct FloatstingerTally {
    /// The end of a wing.
    private static let wing = 31

    private(set) var check: UInt32 = 0
    private(set) var hits = 0, spits = 0

    private static func values(_ events: [FloatstingerEvent]) -> [Int] {
        events.flatMap { event in
            switch event {
            // The original reads the place of this sound before it writes it.
            case .play(.mothHurt, _, let volume): [CombatCue.mothHurt.rawValue, volume]
            case .play(let cue, let at, let volume): [cue.rawValue, at.x, at.y, at.z, volume]
            case .spit(let from, let to): [60, from.x, from.y, from.z, to.x, to.y, to.z]
            }
        }
    }

    private static func values(of boss: Floatstinger, blow: Int, push: SIMD3<Int>, seed: UInt32) -> [Int] {
        let control = boss.control, playback = control.playback, hull = boss.hull, flight = control.flight
        let p = flight.position, head = boss.pose.joint(9) &>> 4, wing = boss.pose.joint(Self.wing) &>> 4
        var values = [
            control.state.rawValue, playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time,
            playback.alpha, playback.key, flight.yaw, flight.heading, p.x, p.y, p.z, flight.speed, flight.fallSpeed,
            control.health, control.health == 0 ? 1 : 0, control.isAngry ? 1 : 0, flight.wingRate,
        ]
        values += [hull.top, hull.floor, hull.height, hull.aim, hull.outer, hull.inner, hull.offset.x, hull.offset.y]
        values += [blow, push.x, push.y, push.z, head.x, head.y, head.z, wing.x, wing.y, wing.z]
        return values + Self.values(control.events) + [Int(seed)]
    }

    mutating func add(_ boss: Floatstinger, blow: Int, push: SIMD3<Int>, seed: UInt32) {
        for value in Self.values(of: boss, blow: blow, push: push, seed: seed) {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: value)
        }
        hits += blow > 0 ? 1 : 0
        spits += boss.control.events.count { if case .spit = $0 { true } else { false } }
    }
}

@Test(.needsDisc, arguments: FloatstingerReplay.cases.indices)
func combatFloatstinger(_ n: Int) throws {
    var tally = FloatstingerTally()
    try FloatstingerReplay.cases[n].run(
        seed: 1514 + n, assets: TestDisc.combatAssets().floatstinger, collision: combatStreet(around: [-120, -108]),
        tally: &tally)
    #expect(tally.check == FloatstingerReplay.expected[n])
}

@Test(.needsDisc, arguments: FloatstingerReplay.expectedGrid.indices)
func combatFloatstingerGrid(_ part: Int) throws {
    let assets = try TestDisc.combatAssets().floatstinger, street = try combatStreet(around: [-120, -108])
    var tally = FloatstingerTally()
    for n in (part * 20)..<(part * 20 + 20) {
        FloatstingerReplay.grid(n).run(seed: 1514 + n, assets: assets, collision: street, tally: &tally)
    }
    #expect(tally.check == FloatstingerReplay.expectedGrid[part])
}
