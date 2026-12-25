import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The Split Head on open ground against a Harry who walks as he is told, stands in its way and shoots by the clock.
/// Times are Q12 seconds, distances native Q12 from where the boss starts.
///
/// EUR split_head.c with sharedFunc_800D2E8C of player.c, func_8005C478, chara/anim.c, chara/utils.c and the tables of
/// MAP1_S05.BIN and FAT.ANM at ae9ba34, compiled for the host. SplitHead_Control_8 has just let the boss go, and its
/// volumes fit the first pose. The number of the case plus 1514 is the seed. Every value that an update leaves goes into
/// the checksum: animation, way, flags, the volume that weapons hit, the outline, what it does to Harry, every sound,
/// drop and thread of drool with their arguments, and the state of the generator. Stubs: one wall that stops rays only,
/// a Harry who always stands ready, no particles. Rounded sine and arctangent, floored square root. The original leaves
/// two bytes of the last search undefined while the head is closed. They are zero in both.
struct SplitHeadReplay {
    static let cases = [
        Self(player: [0, 24000], yaw: 2048, tenths: 600),
        Self(player: [0, 24000], yaw: 2048, shot: 40000, period: 6000, damage: 600),
        Self(player: [0, 13000], yaw: 2048, shot: 8000, period: 9000, damage: 900, attack: 34),
        Self(player: [0, 13000], difficulty: .easy, shot: 8000, period: 9000, damage: 900, attack: 34),
        Self(player: [0, 13000], yaw: 1024, difficulty: .hard, shot: 8000, period: 9000, damage: 900, attack: 34),
        Self(
            player: [9000, 9000], walk: [-6000, 0], until: 12288, yaw: 700, shot: 8000, period: 5000, damage: 300,
            attack: 33),
        Self(player: [30000, 5000], walk: [0, 5000], until: 20000, shot: 4000, period: 4096, damage: 500, attack: 33),
        Self(player: [0, -20000], walk: [5000, 0], until: 20000, shot: 4000, period: 2048, damage: 250),
        Self(player: [0, 12000], wall: 6000, tenths: 400),
        Self(
            player: [4000, 26000], walk: [0, -8000], until: 11000, period: 3000, damage: 700, wall: 9000, tenths: 700),
        Self(player: [0, 8000], period: 1000, damage: 60, attack: 5),
        Self(player: [6000, 0], yaw: 3000, period: 700, damage: 90, attack: 5),
    ]
    /// The reference run at 25 Hz, one checksum for each case and one for each part of the grid.
    static let expected: [UInt32] = [
        0x9aca_4256, 0xa10d_4e6e, 0x3781_2976, 0x4425_4d42, 0x4800_8a68, 0xb3c4_bfe4, 0xe781_d639, 0x9e0e_e9b4,
        0x03f7_0f30, 0x559b_ae4c, 0x14c8_f527, 0xa45e_4c8e,
    ]
    static let expectedGrid: [UInt32] = [
        0x8d33_8ced, 0x6843_6d08, 0x42c5_6cc2, 0xc4b6_7895, 0x2a51_9103, 0x59de_cc80, 0xceb9_7f2c, 0x3af4_0005,
    ]

    var player: SIMD2<Int>
    /// His way in a second, and when he turns back.
    var walk = SIMD2<Int>.zero
    var until = 0
    var yaw = 0
    var difficulty = CombatDifficulty.normal
    /// When the first shot hits, and how long he takes for the next.
    var shot = 0
    var period = 0
    var damage = 0
    var attack = 32
    /// A wall across the way that it faces at first.
    var wall: Int?
    /// Length of the run in tenths of a second.
    var tenths = 900

    /// Sides, distances, paces and shots in different rhythms.
    static func grid(_ n: Int) -> Self {
        let side = n * 911 % 24000 - 12000, far = n * 1337 % 40000 - 14000
        return Self(
            player: [side, abs(side) + abs(far) < 9000 ? 12000 : far],
            walk: [(n % 5 - 2) * 2500, (n % 3 - 1) * 3000], until: 6000 + n % 7 * 5000, yaw: n * 577 & 4095,
            difficulty: [.easy, .normal, .hard][n % 3], shot: 3000 + n % 11 * 3000,
            period: n % 6 == 5 ? 0 : 1500 + n % 9 * 900, damage: 40 + n % 8 * 130, attack: n % 4 == 3 ? 34 : 32,
            wall: n % 7 == 4 ? 6000 : nil, tenths: 400)
    }

    func run(seed: Int, hz: Int, assets: SplitHeadAssets, collision: TownCollision, tally: inout SplitHeadTally) {
        let start = SIMD3(player.x, 0, player.y)
        var boss = SplitHead(at: .zero, yaw: 0, player: start, assets: assets)
        // Enough health for every push, so that only the jaws kill him.
        var injury = PlayerInjury(health: 1 << 40), isDead = false, shoved = SIMD2<Int>.zero
        var random = CombatRandom(seed: UInt32(seed)), phase = 0, next = shot
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, delta = (tick + 1) * 4096 / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            let time = until == 0 ? 0 : until - abs(now % (2 * until) - until)
            let harry = start &+ [(walk.x * time) >> 12 + shoved.x, 0, (walk.y * time) >> 12 + shoved.y]
            if period > 0 && now >= next {
                boss.hit(damage << 12, attack: attack)
                next += period
            }

            let step = CombatStep(delta: delta, control: poll ? delta : 0), place = boss.positionQ12
            let result = boss.advance(
                SplitHeadView(step: step, player: harry, difficulty: difficulty),
                in: SplitHead.Surroundings(
                    collision: collision, obstacles: [], recoil: .zero, isHarryDead: isDead,
                    isClear: { !isHidden(from: place, yaw: $0, distance: $1) }),
                random: &random)
            var events = result.cries.flatMap { SplitHeadTally.events($0, random: &random) }
            let health = injury.health
            let cries = injury.press(
                result.force, offset: result.shove, yaw: yaw, changingGait: false,
                isBossAlive: boss.health > 0 && !isDead)
            for cue in cries { events += [cue.rawValue, 32] }
            if result.kills { events += [CombatCue.splitKill.rawValue, 255] }
            // The drops come before the voice, as in SplitHead_Update.
            if let drop = boss.drip(step, random: &random) {
                events += [drop.point.x, drop.point.y, drop.point.z, drop.speed, drop.heading]
            }
            for strand in boss.strands(step) {
                let ends = [strand.from, strand.to].flatMap { [$0.x >> 4, $0.y >> 4, $0.z >> 4] }
                events += [strand.picture, strand.glow] + ends
            }
            events += SplitHeadTally.events(boss.sing(step, random: &random))
            tally.add(
                boss, result: result, damage: health - injury.health, blow: injury.shove.blow, events: events,
                seed: random.seed)
            injury.shove.blow = nil
            shoved &+= result.shove
            isDead = isDead || result.kills
        }
    }

    private func isHidden(from p: SIMD3<Int>, yaw: Int, distance: Int) -> Bool {
        guard let wall else { return false }

        return WallProbe(walls: [(wall, -30000...30000)], from: [p.x, p.z], player: .zero)
            .crosses(GroanerMovement.offset(distance, along: yaw))
    }
}

/// The checksum of a run and what has happened in it.
struct SplitHeadTally {
    private(set) var check: UInt32 = 0
    private(set) var updates = 0
    private(set) var kills = 0
    private(set) var deaths = 0
    private(set) var blows = 0
    private(set) var motions: Set<SplitHeadMotion> = []
    private var wasAlive = true

    static func events(_ cry: SplitHeadCry, random: inout CombatRandom) -> [Int] {
        switch cry {
        case .cue(let cue): return [cue.rawValue, 128]
        case .roar(let volume): return [CombatCue.splitRoar.rawValue, volume]
        case .hush: return [-CombatCue.splitRoar.rawValue]
        case .chew:
            // The box of the blood, SplitHead_Control_1.
            let x = random.rand16() % 1024 - 1024, y = random.rand16() % 2048, z = random.rand16() % 1024 - 1024
            return [7, 2, x, -y - 4096, z]
        }
    }

    static func events(_ sounds: (steps: [SplitHeadVoice.Step], voice: CombatCue?)) -> [Int] {
        var events = [Int]()
        for step in sounds.steps {
            let way = GroanerMovement.offset(SplitHeadVoice.Step.distance, along: step.yaw)
            events += [CombatCue.splitStep.rawValue, step.volume, step.pitch, way.x, way.y]
        }
        if let cue = sounds.voice { events += [cue.rawValue, 128] }
        return events
    }

    /// PlayerState 23 to 30.
    private static func state(_ blow: PlayerShove.Blow?) -> Int {
        switch blow {
        case .knock(let turn):
            switch turn {
            case 512..<1536: 26
            case 1536..<2560: 24
            case 2560..<3584: 25
            default: 23
            }
        case .stagger(let forward): forward ? 30 : 29
        case .death, .swallowed, nil: 0
        }
    }

    mutating func add(
        _ boss: SplitHead, result: SplitHead.Result, damage: Int, blow: PlayerShove.Blow?, events: [Int], seed: UInt32
    ) {
        let control = boss.control, playback = control.playback, target = boss.target, p = boss.positionQ12
        func bit(_ flag: Bool) -> Int { flag ? 1 : 0 }
        var values = [
            control.state.rawValue, playback.motion.rawValue * 2 + bit(playback.active), playback.time, playback.alpha,
            playback.key, control.yaw, control.speed, boss.health,
        ]
        values += [
            target.isInJaws, control.hasHarry, control.looksLeft, boss.hasOpened, control.stridesForward,
            control.isShaken,
        ].map(bit)
        values += [
            p.x, p.z, control.lookTimer, control.way & 4095, control.roarTimer, control.bend, control.strideRate,
        ]
        values += [target.top, target.bottom, target.middle, target.radius, target.offset.x, target.offset.y]
        values += [result.shove.x, result.shove.y, damage, Self.state(blow), bit(result.kills)]
        values += boss.hull.points.flatMap { [$0.x, $0.y] }
        for value in values + events { mix(UInt32(truncatingIfNeeded: value)) }
        mix(seed)

        updates += 1
        kills += bit(result.kills)
        deaths += bit(wasAlive && boss.health == 0)
        wasAlive = boss.health > 0
        blows += bit(blow != nil)
        motions.insert(playback.motion)
    }

    mutating func restart() -> UInt32 {
        defer { check = 0 }
        return check
    }

    private mutating func mix(_ value: UInt32) { check = check &* 31 &+ value }
}

@Test(.needsDisc, arguments: SplitHeadReplay.cases.indices)
func combatSplitHead(_ n: Int) throws {
    var tally = SplitHeadTally()
    try SplitHeadReplay.cases[n].run(
        seed: 1514 + n, hz: 25, assets: TestDisc.combatAssets().splitHead, collision: combatStreet(), tally: &tally)
    #expect(tally.check == SplitHeadReplay.expected[n])
}

@Test(.needsDisc, arguments: SplitHeadReplay.expectedGrid.indices)
func combatSplitHeadGrid(_ part: Int) throws {
    let assets = try TestDisc.combatAssets().splitHead, street = try combatStreet()
    var tally = SplitHeadTally()
    for n in (part * 20)..<(part * 20 + 20) {
        SplitHeadReplay.grid(n).run(seed: 1514 + n, hz: 25, assets: assets, collision: street, tally: &tally)
    }
    #expect(tally.check == SplitHeadReplay.expectedGrid[part])
}
