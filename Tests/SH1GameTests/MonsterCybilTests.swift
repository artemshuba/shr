import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Cybil on an empty merry-go-round against a Harry who walks as he is told, shoots by the clock and reels for as long as
/// he is told. Times are Q12 seconds, distances native Q12 on the map.
///
/// EUR monster_cybil.c and func_800E636C of map6_s04_2.c with chara/combat.c, chara/anim.c and chara/utils.c, and the
/// tables of MAP6_S04.BIN and MSB.ANM at ae9ba34, compiled for the host. func_800E2724 has just run, as the scene before
/// the fight leaves it. The number of the case plus 1514 is the seed. Every value that an update leaves goes into the
/// checksum: phase, both halves with their animation, turn, way, place, speed, health, the counters of her decisions, the
/// arm, the pistol, the volumes, the blow with its shove, the speed, the angle and the hum of the merry-go-round, four
/// joints, every sound with its place, the flash, the blood, and the state of the generator. Stubs: air that stops
/// nobody, one wall and Harry for the rays, half of the world for what the screen shows. Rounded sine and arctangent.
struct MonsterCybilReplay {
    static let cases = [
        Self(player: [102400, 409600], yaw: 3840, eye: [102400, 409600], held: 12000),
        Self(
            isDark: false, isLocked: true, player: [102400, 409600], yaw: 3840, shot: 6000, period: 3000, damage: 200,
            eye: [102400, 400000], held: 12000, isBehind: true),
        Self(
            player: [86016, 401408], walk: [3000, 4000], until: 5000, yaw: 1024, shot: 9000, period: 2500, damage: 120,
            eye: [81920, 409600], spin: 500, held: 16000),
        Self(
            player: [73728, 417792], walk: [0, -5000], until: 8000, shot: 4000, period: 1500, damage: 300,
            eye: [81920, 409600], look: 2048, held: 9000, isBehind: true),
        Self(
            isDark: false, player: [98304, 393216], walk: [14000, 0], until: 2000, yaw: 2048, shot: 20000, period: 1200,
            damage: 60, eye: [81920, 409600], look: 1024, spin: -400, held: 12000),
        Self(
            player: [90112, 409600], yaw: 3000, shot: 5000, period: 4000, damage: 700, eye: [90112, 409600],
            spin: 1300, wall: Wall(z: 413696, x: 77824...102400), held: 20000),
        Self(
            player: [81920, 385024], walk: [2500, 0], until: 9000, yaw: 700, eye: [81920, 409600], look: 3000,
            spin: 300,
            held: 12000, isBehind: true, dies: 60000),
        Self(
            isDark: false, player: [96256, 414000], yaw: 2560, shot: 2000, period: 1000, damage: 40,
            eye: [96256, 414000], held: 30000),
    ]
    /// The reference run at 25 Hz, one checksum for each case and one for each part of the grid.
    static let expected: [UInt32] = [
        0x4d6a_d247, 0xc146_c2b6, 0x6ebc_2b92, 0x4325_6c95, 0xc946_4a97, 0xe03d_cd15, 0xea5e_d9db, 0xb62a_4dc7,
    ]
    static let expectedGrid: [UInt32] = [
        0xce99_3357, 0x5075_ba6c, 0x053f_e4f8, 0x521b_31a7, 0xc01d_8f36, 0x9a1a_19b4, 0x9bdc_bcd6, 0xbc52_f22b,
    ]

    struct Wall {
        let z: Int
        let x: ClosedRange<Int>
    }

    var isDark = true
    /// Whether Harry aims at her.
    var isLocked = false
    var player: SIMD2<Int>
    /// His way in a second, X and Z, and when he turns back.
    var walk = SIMD2<Int>.zero
    var until = 0
    var yaw = 0
    /// When the first shot hits, and how long he takes for the next.
    var shot = 0, period = 0
    var damage = 0
    /// Where the camera is, where it looks, and how far it turns in a second.
    var eye: SIMD2<Int>
    var look = 0, spin = 0
    var wall: Wall?
    /// How long he stays in her hands, and whether she has him from behind.
    var held: Int
    var isBehind = false
    var dies = Int.max
    /// Length of the run in tenths of a second.
    var tenths = 900

    init(
        isDark: Bool = true, isLocked: Bool = false, player: SIMD2<Int>, walk: SIMD2<Int> = .zero, until: Int = 0,
        yaw: Int = 0, shot: Int = 0, period: Int = 0, damage: Int = 0, eye: SIMD2<Int>, look: Int = 0, spin: Int = 0,
        wall: Wall? = nil, held: Int, isBehind: Bool = false, dies: Int = .max, tenths: Int = 900
    ) {
        self.isDark = isDark
        self.isLocked = isLocked
        self.player = player
        self.walk = walk
        self.until = until
        self.yaw = yaw
        self.shot = shot
        self.period = period
        self.damage = damage
        self.eye = eye
        self.look = look
        self.spin = spin
        self.wall = wall
        self.held = held
        self.isBehind = isBehind
        self.dies = dies
        self.tenths = tenths
    }

    /// Harry all over the merry-go-round, at different paces, with shots in different rhythms and a camera that turns.
    static func grid(_ n: Int) -> Self {
        Self(
            isDark: n % 2 == 1, isLocked: n % 3 == 0, player: [61440 + n * 9110 % 40960, 389_120 + n * 5337 % 40960],
            walk: [(n % 5 - 2) * 2500, (n % 3 - 1) * 2900], until: 4000 + n % 7 * 3000, yaw: n * 577 & 4095,
            shot: 5000 + n % 11 * 3000, period: n % 6 == 5 ? 0 : 1500 + n % 9 * 1700, damage: 40 + n % 8 * 60,
            eye: [81920 + (n % 9 - 4) * 5000, 409_600 + (n % 7 - 3) * 6000], look: n * 911 & 4095,
            spin: n % 4 == 1 ? 700 : n % 4 == 2 ? -260 : 0, wall: n % 7 == 4 ? Wall(z: 413_696, x: 69632...90112) : nil,
            held: 4000 + n % 5 * 5000, isBehind: n % 2 == 1, dies: n % 13 == 6 ? 90000 : .max, tenths: 600)
    }

    func run(
        seed: Int, assets: MonsterCybilAssets, collision: TownCollision, tally: inout MonsterCybilTally,
        note: ([Int]) -> Void = { _ in }
    ) {
        var boss = MonsterCybil(assets: assets), stage = MonsterCybilStage(), harry = MonsterCybilTarget()
        var random = CombatRandom(seed: UInt32(seed)), next = shot
        let hz = 25
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, delta = (tick + 1) * 4096 / hz - now
            let time = until == 0 ? 0 : until - abs(now % (2 * until) - until)
            let place = SIMD3(player.x + (walk.x * time) >> 12, 0, player.y + (walk.y * time) >> 12)
            stage.advance(&boss, now: now)
            harry.advance(now, held: held)
            if period > 0 && now >= next {
                boss.hit(damage << 12 - boss.control.damage)
                next += period
            }

            let view = view(
                step: CombatStep(delta: delta, control: delta, gravity: (delta * 40141) >> 12), now: now, at: place,
                harry: harry, height: boss.position.y, collision: collision)
            boss.advance(view, random: &random)
            let values = tally.add(boss, harry: &harry, seed: random.seed)
            note(values)
            guard boss.control.health > 0 else { return }
        }
    }

    private func view(
        step: CombatStep, now: Int, at place: SIMD3<Int>, harry: MonsterCybilTarget, height: Float,
        collision: TownCollision
    ) -> MonsterCybilView {
        let isDead = now >= dies, angle = look + (spin * now) >> 12
        return MonsterCybilView(
            step: step,
            harry: harry.seen(at: place, speed: walk.x > 12288 ? walk.x : 0, isBehind: isBehind, isDead: isDead),
            isDark: isDark, isAimedAt: isLocked,
            isOnScreen: { low, high in
                let x = (low.x + high.x) >> 1 - eye.x, z = (low.z + high.z) >> 1 - eye.y
                return x * CombatAngles.sine(angle) + z * CombatAngles.sine(angle + 1024) > 0
            },
            move: { $2 }, trace: { trace(from: $0, along: $1, harry: place) },
            isBlocked: { crosses(from: $0, along: $1) },
            strike: { attack, hand, yaw, eyes in
                var sweep = MeleeSweep()
                return sweep.strike(
                    attack, offset: attack.window.lowerBound, origin: hand, angles: CombatAngles(yaw: yaw, pitch: 1024),
                    eye: CombatSpace.world(eyes), target: .harry(CombatSpace.world(place)),
                    collision: collision)
            })
    }

    /// The first thing on the way: the wall, or Harry as an upright cylinder of 0.23 m that nothing passes over.
    private func trace(
        from start: SIMD3<Int>, along way: SIMD3<Int>, harry: SIMD3<Int>
    ) -> MonsterCybilView.Obstacle? {
        let gap = harry &- start, square = way.x * way.x + way.z * way.z, along = gap.x * way.x + gap.z * way.z
        if along > 0 && along < square {
            let near = (way &* (along * 4096 / square)) &>> 12, x = near.x - gap.x, z = near.z - gap.z
            if x * x + z * z < 942 * 942 && !crosses(from: start, along: near) { return .harry(at: start &+ near) }
        }
        return crosses(from: start, along: way) ? .wall : nil
    }

    private func crosses(from start: SIMD3<Int>, along way: SIMD3<Int>) -> Bool {
        guard let wall else { return false }

        let from = start.z - wall.z, to = from + way.z
        return (from < 0) != (to < 0) && wall.x.contains(start.x + way.x * -from / way.z)
    }
}

/// func_800E2950 without its camera: a second of stillness, the pistol, and the second phase.
private struct MonsterCybilStage {
    private enum Step { case fight, still, plays, over }

    private var step = Step.fight, start = 0

    mutating func advance(_ boss: inout MonsterCybil, now: Int) {
        switch step {
        case .fight:
            guard boss.control.phase == .waits else { return }

            // The scene takes one more update before it cuts.
            if start == 0 {
                start = -1
                return
            }
            boss.beginDisarming()
            boss.freeze(true)
            start = now
            step = .still
        case .still:
            if now - start >= 4096 { step = .plays }
        case .plays:
            boss.freeze(false)
            guard boss.control.hasDisarmed else { return }

            boss.beginLastPhase()
            step = .over
        case .over: break
        }
    }
}

/// How long Harry reels from each attack: attackReceived with the states that Cybil looks at.
struct MonsterCybilTarget {
    /// Her attacks by number, and -1 when nothing has him.
    fileprivate var attack = -1
    private var last = -1, since = 0, time = 0, gripTime = 0

    mutating func advance(_ now: Int, held: Int) {
        guard attack != -1 else {
            last = -1
            return
        }

        if attack != last {
            last = attack
            since = now
        }
        time = now - since
        var isOver = time >= 3000
        if attack == 63 { isOver = time >= 18432 }
        if attack == 66 {
            gripTime = 923 * 4096 + (time < 819 ? 0 : (time - 819) * 10 % (11 * 4096))
            isOver = time >= held
        }
        if isOver {
            attack = -1
            last = -1
        }
    }

    func seen(at place: SIMD3<Int>, speed: Int, isBehind: Bool, isDead: Bool) -> MonsterCybilView.Harry {
        let fall: MonsterCybilView.Harry.Fall? =
            attack == 63 ? (time < 4096 ? .flies : time < 12288 ? .lies : .rises) : nil
        return MonsterCybilView.Harry(
            position: place, middle: -4505, speed: speed, isStruck: attack != -1, isProtected: false, isDead: isDead,
            fall: fall,
            grip: gripTime == 0 ? nil : .init(side: attack == 66 ? (isBehind ? .back : .front) : nil, time: gripTime))
    }
}

/// The checksum of a run and what has happened in it.
struct MonsterCybilTally {
    private(set) var check: UInt32 = 0
    private(set) var hits: [Int: Int] = [:]
    private(set) var shots = 0, rides = 0

    /// What an update says, in the order of the original.
    private static func values(_ events: [MonsterCybilEvent]) -> [Int] {
        events.flatMap { event -> [Int] in
            switch event {
            case .play(let cue, let at, let volume): [cue.rawValue, at.x, at.y, at.z, volume]
            case .step(let at, let pitch): [CombatCue.metal.rawValue, at.x, at.y, at.z, 128, pitch]
            case .turns(let isTurning): [CombatCue.carousel.rawValue * (isTurning ? 1 : -1)]
            case .trip: [7777]
            case .flash(let pitch, let yaw): [9063, pitch, Int(Int16(truncatingIfNeeded: yaw))]
            case .hit(let blow) where blow.attack.bloodSize > 0:
                [8000 + blow.attack.bloodSize, blow.point.x, blow.point.y, blow.point.z]
            case .hit, .shove, .drain: []
            }
        }
    }

    private static func values(of half: MonsterCybilHalf) -> [Int] {
        let playback = half.playback
        return [
            playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time, playback.alpha, playback.key,
        ]
    }

    private static func values(of boss: MonsterCybil) -> [Int] {
        let control = boss.control, p = control.position
        // The first look of her model has no number of its own.
        let hands = control.isArmed ? 2 : control.hasDrawn ? 1 : 17
        return [control.phase.rawValue, control.lower.act.rawValue, control.upper.act.rawValue]
            + values(of: control.lower) + values(of: control.upper)
            + [control.yaw & 4095, (control.way + control.yaw) & 4095, p.x, p.y, p.z, control.speed, control.health]
            + [control.health <= 0 ? 1 : 0, control.detour.rawValue, control.count, control.arm, control.shotsLeft]
            + [control.horse, hands, -6553, -4300, control.radius, 942, control.offset.x, control.offset.y]
    }

    mutating func add(_ boss: MonsterCybil, harry: inout MonsterCybilTarget, seed: UInt32) -> [Int] {
        var damage = 0, push = SIMD3<Int>.zero
        for event in boss.events {
            switch event {
            case .hit(let blow):
                damage += blow.damage
                push &+= blow.push
                harry.attack = blow.attack.rawValue
                hits[blow.attack.rawValue, default: 0] += 1
            case .shove: push.z = 4096
            case .drain(let amount): damage = amount
            case .flash: shots += 1
            case .play(.cybilRide, _, _): rides += 1
            case .play, .step, .turns, .trip: break
            }
        }

        var values = Self.values(of: boss) + [damage, push.x, push.y, push.z, harry.attack]
        values += [boss.ride.speed, boss.ride.angle, boss.ride.hum]
        for joint in [1, 2, 10, 17] {
            let place = boss.pose.joint(joint) &>> 4
            values += [place.x, place.y, place.z]
        }
        values += Self.values(boss.events) + [Int(seed)]
        for value in values { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
        return values
    }
}

@Test(.needsDisc, arguments: MonsterCybilReplay.cases.indices)
func combatMonsterCybil(_ n: Int) throws {
    var tally = MonsterCybilTally()
    try MonsterCybilReplay.cases[n].run(
        seed: 1514 + n, assets: TestDisc.combatAssets().monsterCybil, collision: combatStreet(around: [-120, -108]),
        tally: &tally)
    #expect(tally.check == MonsterCybilReplay.expected[n])
}

@Test(.needsDisc, arguments: MonsterCybilReplay.expectedGrid.indices)
func combatMonsterCybilGrid(_ part: Int) throws {
    let assets = try TestDisc.combatAssets().monsterCybil, street = try combatStreet(around: [-120, -108])
    var tally = MonsterCybilTally()
    for n in (part * 20)..<(part * 20 + 20) {
        MonsterCybilReplay.grid(n).run(seed: 1514 + n, assets: assets, collision: street, tally: &tally)
    }
    #expect(tally.check == MonsterCybilReplay.expectedGrid[part])
}
