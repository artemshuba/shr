import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// One puppet from its spawn on. Times are Q12 seconds, distances and speeds native Q12.
///
/// EUR puppet_nurse.c and unk_m3s03.c with chara/combat.c 104–940 and 1172–1945, chara/anim.c, collision/los.c,
/// view/vw_calc.c, the hearing and sight of game_sys_states.c and Savegame_EnemyStateUpdate at ae9ba34, compiled
/// for the host with the PAL PRS.ANM and the tables of MAP3_S03. The puppet starts at the origin and faces along Z.
/// Harry does not react: a contact holds attackReceived for `frees`, and a grab npcIdxs with it. Stubs: flat ground
/// that stops nobody, one wall that only rays see, blood that is counted and not drawn. Rounded sine and arctangent,
/// floored square root, the SQRT table of the PAL disc. Terms with g_DeltaTime run on every tick. The PAL poll gates
/// the rolls for a new way in controls 9, 11 and 12 with their searches, the random brake of control 8, the decay
/// of a push and the easing of the cylinder.
struct PuppetReplay {
    struct Blow {
        enum Damage {
            case points(Int)
            /// Exactly this much Q12 health is left.
            case leave(Int)
        }

        let at: Int
        let damage: Damage
        /// The attack ID of Harry's weapon.
        let attack: Int
        let push: SIMD3<Int>

        init(at: Int, _ damage: Damage, by attack: Int, push: SIMD3<Int> = .zero) {
            self.at = at
            self.damage = damage
            self.attack = attack
            self.push = push
        }
    }

    static let cases = [
        Self(start: 1, player: [300, 30000], frees: 3000, tenths: 300),
        Self(start: 1, light: .lamp, player: [300, 60000], frees: 3000, tenths: 300),
        Self(species: .doctor, start: 1, light: .dark, player: [300, 90000], frees: 3000, tenths: 300),
        Self(start: 10, player: [300, 30000], walk: [0, -2500], frees: 3000, tenths: 200),
        Self(start: 11, light: .lamp, player: [-900, 50000], walk: [0, -2500], frees: 4000, tenths: 250),
        Self(
            species: .doctor, start: 10, difficulty: .hard, player: [0, 9000], facing: 1024, frees: 6000, tenths: 200),
        Self(start: 19, player: [0, 7000], frees: 6000, tenths: 200),
        Self(start: 20, difficulty: .easy, player: [2000, 7000], facing: 100, frees: 7000, tenths: 200),
        Self(start: 21, difficulty: .hard, player: [0, 7000], frees: 7000, tenths: 200),
        Self(species: .doctor, start: 19, player: [-2000, 8000], facing: 0, frees: 7000, tenths: 200),
        Self(start: 19, player: [0, 7000], mate: 5000, frees: 12000, tenths: 200),
        Self(start: 22, difficulty: .easy, player: [0, 7000], facing: 0, mate: 5000, frees: 20000, tenths: 240),
        Self(
            species: .doctor, start: 19, difficulty: .hard, player: [1500, 7000], facing: 1800, mate: 5000, frees: 3000,
            tenths: 240),
        Self(start: 19, player: [0, 7000], protected: true, frees: 6000, tenths: 200),
        Self(start: 19, difficulty: .hard, player: [0, 7000], protected: true, frees: 6000, tenths: 200),
        Self(start: 19, player: [0, -7000], frees: 6000, tenths: 200),
        Self(start: 19, light: .dark, noise: 40, player: [0, 12000], frees: 6000, tenths: 250),
        Self(start: 19, light: .lamp, player: [0, 14000], walk: [1500, 0], frees: 6000, tenths: 250),
        Self(start: 19, player: [0, 9000], frees: 6000, tenths: 250, wall: 4000),
        Self(start: 19, light: .lamp, player: [0, 20000], frees: 6000, tenths: 300, wall: 9000),
        Self(start: 1, player: [0, 60000], frees: 3000, tenths: 150, blows: [Blow(at: 3000, .points(100), by: 1)]),
        Self(
            start: 19, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [
                Blow(at: 3000, .points(100), by: 0, push: [0, 0, -500]),
                Blow(at: 9000, .points(100), by: 4, push: [300, -200, -900]),
                Blow(at: 15000, .points(100), by: 35, push: [0, 0, -300]), Blow(at: 30000, .points(60), by: 5),
            ]),
        Self(
            start: 20, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [
                Blow(at: 3000, .points(160), by: 1, push: [0, 0, -900]),
                Blow(at: 4000, .points(160), by: 1, push: [0, 0, -900]),
                Blow(at: 12000, .points(400), by: 33, push: [0, 0, -900]), Blow(at: 18000, .points(60), by: 2),
            ]),
        Self(
            start: 19, player: [0, 9000], frees: 6000, tenths: 150,
            blows: [Blow(at: 3000, .leave(491520), by: 1, push: [0, 0, -900])]),
        Self(
            start: 19, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [Blow(at: 3000, .leave(491520), by: 1, push: [0, 0, -9000]), Blow(at: 30000, .points(10), by: 9)]),
        Self(
            species: .doctor, start: 19, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [Blow(at: 3000, .leave(491521), by: 1, push: [0, 0, -9000]), Blow(at: 9000, .points(10), by: 9)]),
        Self(
            start: 19, difficulty: .hard, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [Blow(at: 3000, .leave(409600), by: 1, push: [0, 0, 9000]), Blow(at: 30000, .points(10), by: 9)]),
        Self(
            start: 19, difficulty: .hard, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [Blow(at: 3000, .leave(409600), by: 1, push: [0, 0, 9000]), Blow(at: 50000, .points(10), by: 9)]),
        Self(
            start: 19, player: [0, 9000], frees: 6000, aimed: 40000, tenths: 200,
            blows: [
                Blow(at: 3000, .points(2000), by: 35, push: [0, -300, 9000]), Blow(at: 20000, .points(100), by: 9),
            ]),
        Self(
            species: .doctor, start: 19, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [Blow(at: 3000, .points(2000), by: 35, push: [5000, -300, -9000])]),
        Self(
            start: 19, player: [0, 4000], mate: 5000, frees: 30000, tenths: 200,
            blows: [
                Blow(at: 14000, .points(160), by: 1, push: [0, 0, -900]),
                Blow(at: 24000, .points(2000), by: 1, push: [0, 0, -900]),
            ]),
        Self(start: 19, player: [0, 7000], frees: 6000, tenths: 200, dies: 16000),
        Self(start: 19, player: [0, 3500], walk: [0, 900], mate: 5000, frees: 6000, tenths: 200),
        Self(
            start: 19, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [
                Blow(at: 3000, .points(360), by: 1, push: [0, 0, -900]),
                Blow(at: 3500, .leave(400000), by: 1, push: [0, 0, -900]),
            ]),
        Self(start: 19, player: [0, 7000], mate: -14000, frees: 6000, tenths: 200),
        Self(
            start: 20, player: [0, 9000], frees: 6000, tenths: 200,
            blows: [Blow(at: 3000, .leave(409600), by: 1, push: [9000, 0, 0]), Blow(at: 40000, .points(10), by: 9)]),
    ]

    var species = PuppetSpecies.nurse
    /// The spawn step, 1 through 27.
    var start: Int
    var difficulty = CombatDifficulty.normal
    var light = EnemyLight.day
    var noise = 0
    var player: SIMD2<Int>
    var facing = 2048
    var walk = SIMD2<Int>.zero
    /// Another Nurse stands this far along Z.
    var mate: Int?
    var protected = false
    /// How long an attack keeps Harry busy.
    var frees: Int
    /// Harry aims at the puppet until then.
    var aimed = 0
    /// Length of the run in tenths of a second.
    var tenths: Int
    /// A wall across Z.
    var wall: Int?
    /// Harry's health is gone from then on.
    var dies = Int.max
    var blows: [Blow] = []

    /// Spawns, sides, lights and hits in different rhythms.
    static func grid(_ n: Int) -> Self {
        let weapons = [0, 1, 4, 35, 5, 2], push = n % 5 * 700 - 1400
        return Self(
            species: n % 4 == 3 ? .doctor : .nurse, start: n % 27 + 1,
            difficulty: [.easy, .normal, .hard][n % 3], light: [.day, .lamp, .dark][n / 3 % 3],
            noise: n / 9 % 4 * 20, player: [((n * 1337) & 8191) - 4096, 3000 + n * 911 % 9000],
            facing: (n * 640) & 4095, walk: [0, n % 6 == 5 ? -700 : 0], mate: n % 7 == 2 ? 5000 : nil,
            protected: n % 8 == 1, frees: 3000 + n % 5 * 2500, aimed: n % 10 * 3000, tenths: 160,
            wall: n % 11 == 4 ? 2000 : nil, dies: n % 17 == 6 ? 30000 : .max,
            blows: [
                Blow(at: 4000 + 170 * n, .points(60), by: weapons[n % 6], push: [push, -200, 900 - push]),
                Blow(at: 15000 + 90 * n, .points(180), by: weapons[n / 6 % 6], push: [0, 0, push]),
                Blow(at: 28000 + 50 * n, .points(330), by: weapons[n / 2 % 6], push: [push, 0, 300]),
                Blow(at: 42000 + 40 * n, .points(420), by: weapons[n / 4 % 6], push: [-push, 0, push]),
                Blow(at: 55000 + 20 * n, .points(90), by: weapons[n % 5]),
            ])
    }

    func run(seed: Int, hz: Int, assets: PuppetAssets, collision: TownCollision, tally: inout PuppetTally) {
        var actor = PuppetActor(self, seed: seed, assets: assets, collision: collision)
        var phase = 0, next = 0
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, dt = (tick + 1) * 4096 / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }

            while next < blows.count && now + 1 >= blows[next].at {
                actor.take(blows[next])
                next += 1
            }

            tally.add(actor.advance(at: now, step: CombatStep(delta: dt, control: poll ? 164 : 0)))
        }
        if actor.puppet.health.gone { tally.ended += 1 }
    }
}

/// Every path uses the same two sets of models and motions, which take a while to decode.
enum PuppetCast {
    private static let decoded = Result {
        let library = try TestDisc.library()
        return try PuppetSpecies.allCases.map { try PuppetAssets(library, species: $0) }
    }

    static func assets(_ species: PuppetSpecies) throws -> PuppetAssets {
        try #require(decoded.get().first { $0.species == species })
    }
}

struct PuppetTally {
    var check: UInt32 = 0
    var updates = 0, ended = 0

    mutating func add(_ row: [Int]) {
        for value in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
        updates += 1
    }
}

/// A puppet with a Harry who only remembers when he was last hit.
struct PuppetActor {
    let replay: PuppetReplay
    let assets: PuppetAssets
    let collision: TownCollision
    private(set) var puppet: Puppet
    private(set) var random: CombatRandom
    private var pack = EnemyPack()
    private var struck: (at: Int, grab: Bool)?

    init(_ replay: PuppetReplay, seed: Int, assets: PuppetAssets, collision: TownCollision) {
        self.replay = replay
        self.assets = assets
        self.collision = collision
        random = CombatRandom(seed: UInt32(seed))
        let start = replay.start - 1
        let look =
            assets.species == .doctor
            ? PuppetLook(head: 0, palette: 0) : PuppetLook(head: start / 3 % 3, palette: start % 3)
        puppet = Puppet(
            at: .zero, yaw: 0, spawn: PuppetControl.Spawn.allCases[start / 9], look: look,
            difficulty: replay.difficulty, assets: assets)
        pack.place(2, puppetAt: replay.mate.map { [0, 0, $0] })
    }

    mutating func take(_ blow: PuppetReplay.Blow) {
        let damage =
            switch blow.damage {
            case .points(let n): n * 4096
            case .leave(let n): puppet.health.amount - n
            }
        puppet.hit(damage, attack: blow.attack, push: blow.push)
    }

    mutating func advance(at now: Int, step: CombatStep) -> [Int] {
        let p = puppet.positionQ12
        let harry = SIMD3(
            replay.player.x + ((replay.walk.x * now) >> 12), 0, replay.player.y + ((replay.walk.y * now) >> 12))
        let busy = struck.map { now - $0.at < replay.frees } ?? false
        let probe = WallProbe(
            walls: replay.wall.map { [($0, -6000...20000)] } ?? [], from: [p.x, p.z], player: [harry.x, harry.z])
        let view = PuppetView(
            point: harry, yaw: replay.facing, noise: replay.noise, light: replay.light,
            health: now >= replay.dies ? -1 : 409600, protected: replay.protected,
            held: busy && struck?.grab == true, struck: busy, accompanied: pack.hasPuppet(near: p, besides: 1),
            step: step)

        // The wall also covers Harry from the slash, up to the near side of his body.
        let line = SIMD2(harry.x - p.x, harry.z - p.z)
        let shield = Double(line.x * line.x + line.y * line.y).squareRoot()
        let near = SIMD2<Int>(SIMD2<Double>(line) * (1 - 942 / shield))

        var pool = 0
        let result = puppet.advance(
            view,
            in: .init(
                harry: probe.crosses(near) ? nil : .harry(CombatSpace.world(harry)), collision: collision,
                obstacles: [],
                targeted: now < replay.aimed),
            probe: probe, hidden: { probe.crosses(line) }, random: &random
        ) { layout, _, _, _ in pool = layout.rawValue }

        let points = result.strike?.points.count ?? 0
        var damage = 0
        for _ in 0..<points { damage += result.strike?.damage(random: &random) ?? 0 }
        if result.caught { _ = random.damageQ12(0) }
        // The original bleeds on every update. SHR waits for the next PAL poll, which `bleeds` tells.
        let splashes = (result.strike?.share ?? 0) > 0 ? points : 0
        if splashes > 0 || (!busy && (points > 0 || result.caught)) { struck = (now, result.caught) }

        let sounds = result.sounds.flatMap { sound in
            let (cue, volume) = assets.voice[sound.cry.rawValue]
            return [cue.id, volume, sound.point.x, sound.point.y, sound.point.z]
        }
        return sounds + controlRow + bodyRow
            + [pool, damage, splashes, splashes * PuppetSlash.nurse.bloodSize, Int(random.seed)]
    }

    private var controlRow: [Int] {
        let control = puppet.control, clock = control.clock, health = puppet.health, p = puppet.positionQ12
        let flags = [
            control.landed, health.gone, control.fallen, control.fallen && !health.gone, health.gone, control.spared,
        ]
        return [
            control.state.rawValue, control.step.rawValue, clock.motion.rawValue * 2 + (clock.active ? 1 : 0),
            clock.time, clock.alpha, clock.key, control.yaw, p.x, p.y, p.z, control.speed, control.fallSpeed,
            control.heading, control.timer, control.alert, health.strain, health.phase.rawValue, control.push.x,
            control.push.y, control.push.z, health.amount,
            flags.enumerated().reduce(0) { $1.element ? $0 | 1 << $1.offset : $0 },
        ]
    }

    private var bodyRow: [Int] {
        let hull = puppet.hull
        return [
            hull.top, hull.floor, hull.height, hull.aim, hull.outer, hull.inner, hull.box.x, hull.box.y,
            hull.cylinder.x, hull.cylinder.y,
        ]
    }
}

@Test(.needsDisc)
func combatPuppets() throws {
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0x0a6dd99e, 0xddcad9d1, 0x855dfb67, 0x42bb2d0e, 0xb38e3ede, 0x8902fcdd, 0x22ae7b14, 0x6d599413,
            0x01c725ec, 0xf5a55649, 0x6f29567b, 0x523a4034, 0x804ff0ec, 0xe138a13e, 0x277245d0, 0x1d3631ef,
            0x2c508d15, 0xd96f8954, 0xa36e9dfe, 0xcebc04e7, 0xa4e488c5, 0xf92f9396, 0x927a633b, 0xcd08a241,
            0x30a0e7e7, 0xea8381ba, 0x542c77c7, 0x3e598028, 0xfea7510b, 0x30fcb4c4, 0x5117c953, 0x7b823414,
            0x965a78b7, 0x612aac38, 0xf97fee39, 0xadc03cd0,
        ],
        120: [
            0x73425af5, 0xce475d61, 0x80e5632f, 0xb4b49081, 0xd6451d16, 0x21509d3d, 0x5b9bee0e, 0x03664cd7,
            0xa246cddd, 0x02bcc2e3, 0x582acbb9, 0x4991a145, 0xa08c83e4, 0x481d986a, 0x62778aab, 0x2c19a4ba,
            0x5474de53, 0xef9d826d, 0xba5cf1fb, 0xa10a8129, 0x03840b3f, 0x33709c88, 0xaa94af16, 0xc681e731,
            0xa609cdf8, 0x4e6c4b8a, 0x56adec87, 0x2b3d8b22, 0xb74eda94, 0xdc06d79c, 0xbb8492e3, 0x9d8f0f93,
            0xdf6b6dd6, 0xce8524ba, 0x9d1ee072, 0xc19ae54e,
        ],
    ]
    var tally = PuppetTally()
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == PuppetReplay.cases.count)
        for (i, q) in PuppetReplay.cases.enumerated() {
            tally.check = 0
            try q.run(
                seed: 1514 + i, hz: hz, assets: PuppetCast.assets(q.species), collision: collision,
                tally: &tally)
            #expect(tally.check == checks[i], "Path \(i) at \(hz) Hz")
        }
    }
}

/// Thirty spawns each, so that the parts run side by side.
@Test(.needsDisc, arguments: [25, 120], 0..<8)
func combatPuppetGrid(hz: Int, part: Int) throws {
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0x2e3f8e86, 0x2ae79855, 0x2fc6908d, 0xeecb44d6, 0xd06fd289, 0xa818f8bb, 0x09b4556d, 0xe845321d,
        ],
        120: [
            0x37c5b4b3, 0x0bdbdb8f, 0x4973cda6, 0x5a77f641, 0xe6342130, 0x640553bd, 0x884942a8, 0xe3d7c88b,
        ],
    ]
    var tally = PuppetTally()
    for n in (part * 30)..<(part * 30 + 30) {
        let q = PuppetReplay.grid(n)
        try q.run(
            seed: 1514 + n, hz: hz, assets: PuppetCast.assets(q.species), collision: collision, tally: &tally)
    }
    #expect(tally.check == expected[hz]?[part] && tally.updates == 30 * hz * 16)
}
