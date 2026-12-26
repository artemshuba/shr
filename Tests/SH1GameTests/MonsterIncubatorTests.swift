import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The Incubator against a Harry who walks to and fro and hits it by the clock. Times are Q12 seconds, distances native
/// Q12 on the map.
///
/// EUR monster_incubator.c and lightning.c with their sparks and the shock wave, chara/anim.c and chara/utils.c, and the
/// tables of MAP7_S03.BIN and MAR.ANM at ae9ba34, compiled for the host. func_800DFB74 has just run, as the scene before
/// the fight leaves it. The number of the case plus 1514 is the seed. Every value that an update leaves goes into the
/// checksum: phase, timers, health, flags, animation, turn, volumes, attack, combo, the sounds with their places, every
/// segment of every bolt, every spark, the points and the grid of the wave, and the state of the generator. The square
/// roots, the angles, the rotations and the sine come out like those of the machine code. Stubs: Harry's chest upright over his
/// feet, a camera that sees everything, and a screen on which the wave lies flat.
struct MonsterIncubatorReplay {
    static let cases: [FinaleScript] = [
        .init(player: [572_211, -434_176], tenths: 600),
        .init(
            difficulty: .hard, player: [572_211, -437_000], walk: [9000, 2000], until: 6000, damage: 1_638_400,
            period: 3000, first: 9000, tenths: 600),
        .init(
            difficulty: .easy, player: [560_000, -430_000], walk: [0, 6000], until: 9000, damage: 409_600, period: 1500,
            first: 2000, tenths: 600),
        .init(
            player: [572_211, -424_000], walk: [0, 9000], until: 5000, damage: 4_915_200, period: 2500, first: 4000,
            tenths: 600),
        .init(player: [590_000, -409_000], walk: [0, -8000], until: 7000, hasRounds: false, tenths: 500),
        .init(
            difficulty: .hard, player: [556_000, -399_000], walk: [7000, 0], until: 5000, damage: 8_192_000,
            period: 5000, first: 7000, hasRounds: false, dies: 80000, tenths: 600),
        .init(
            difficulty: .easy, player: [572_211, -430_000], walk: [-12000, 0], until: 8000, damage: 2_048_000,
            period: 700, first: 40000, tenths: 700),
        .init(
            player: [600_000, -440_000], walk: [-3000, 5000], until: 20000, damage: 614_400, period: 900, first: 1000,
            dies: 60000, tenths: 600),
    ]
    /// The reference run at 25 Hz, one checksum for each case and one for each part of the grid.
    static let expected: [UInt32] = [
        0x1520_ca41, 0x059b_d54a, 0x5597_f5b1, 0x6a38_86b3, 0xc814_b0c1, 0x1b42_ed62, 0x3af9_2835, 0xdb00_a1c8,
    ]
    static let expectedGrid: [UInt32] = [
        0xa437_d150, 0xb532_09b1, 0xe0a3_99af, 0xf17e_7b58, 0xe80e_8247, 0x8fa1_3e8e, 0x37b4_7efc, 0xd0c4_886c,
    ]
    /// Where MAP7_S03 puts the boss.
    private static let place = SIMD3(572_211, 0, -408_781)
    /// Sides, distances, paces and hits in different rhythms.
    static func grid(_ n: Int) -> FinaleScript {
        FinaleScript(
            difficulty: [.easy, .normal, .hard][n % 3],
            player: [place.x + ((n * 1531 & 4095) - 2048) * 11, place.z + ((n * 2917 & 4095) - 2048) * 11],
            walk: [(n % 5 - 2) * 3300, (n % 7 - 3) * 2700], until: 3000 + n % 6 * 4000,
            damage: 4096 * (20 + n % 9 * 150), period: n % 4 == 3 ? 0 : 2000 + n % 8 * 1500, first: n % 10 * 3000,
            hasRounds: n % 5 != 2, dies: n % 11 == 5 ? 30000 : 0, tenths: 300)
    }

    static func run(
        _ script: FinaleScript, seed: Int, assets: MonsterIncubatorAssets, tally: inout MonsterIncubatorTally
    ) {
        var random = CombatRandom(seed: UInt32(seed))
        var boss = MonsterIncubator(
            at: place, yaw: 2048, difficulty: script.difficulty, harry: script.place(at: 0), assets: assets)
        script.run { view, damage in
            boss.hit(damage)
            boss.advance(view, random: &random)
            tally.add(boss, seed: random.seed)
        }
    }
}

/// The checksum of a run and what has happened in it.
struct MonsterIncubatorTally {
    private(set) var check: UInt32 = 0
    private(set) var updates = 0, pushes = 0, shocks = 0

    mutating func add(_ boss: MonsterIncubator, seed: UInt32) {
        var values = head(boss)
        for event in boss.events {
            let (cue, at, volume): (CombatCue, SIMD3<Int>, Int)
            switch event {
            case .play(let sample, let point, let level), .lightning(.play(let sample, let point, let level)):
                (cue, at, volume) = (sample, point, level)
            default: continue
            }
            values += [cue.rawValue, at.x, at.y, at.z, volume]
        }
        values += FinaleScript.values(of: boss.lightning, palette: 64)
        if boss.wave.isVisible { values.append(Int(Self.hash(boss.wave))) }
        values.append(Int(seed))

        for value in values { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
        updates += 1
    }

    private mutating func head(_ boss: MonsterIncubator) -> [Int] {
        let control = boss.control, playback = boss.playback, p = boss.positionQ12, hull = boss.hull
        let lightning = boss.lightning, chest = boss.pose.joint(2) &>> 4
        var attack = -1, amount = 0, heading = 0
        for event in boss.events {
            switch event {
            case .push(let way):
                attack = 68
                amount = 1
                heading = way
                pushes += 1
            case .lightning(.shock(let damage)):
                attack = 67
                amount += damage
                shocks += 1
            case .play, .lightning(.play): break
            }
        }

        return [
            control.phase.rawValue, control.step, control.timer, control.patience, control.isBeaten ? 1 : 0,
            control.health, 256 + (control.isGuarded ? 4 : 0) + (control.isBeaten ? 2 : 0),
            playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time, playback.alpha, playback.key,
            control.yaw, p.x, p.y, p.z, hull.top, hull.middle, hull.bottom, hull.middle,
            FinaleHull.radius, FinaleHull.radius, hull.offset.x, hull.offset.y, hull.offset.x,
            hull.offset.y, attack, amount, heading, control.isBeaten ? 2 : 0, lightning.hits, lightning.sinceHit,
            lightning.lead.x, lightning.lead.y, boss.wave.clock, chest.x, chest.y, chest.z,
        ]
    }

    private static func hash(_ wave: ShockWave) -> UInt32 {
        FinaleScript.hash(wave.points.flatMap { [$0.place.x, $0.place.y, $0.light] } + wave.grid.levels.map(Int.init))
    }
}

@Test(.needsDisc, arguments: MonsterIncubatorReplay.cases.indices)
func combatMonsterIncubator(_ n: Int) throws {
    var tally = MonsterIncubatorTally()
    try MonsterIncubatorReplay.run(
        MonsterIncubatorReplay.cases[n], seed: 1514 + n, assets: TestDisc.combatAssets().monsterIncubator, tally: &tally
    )
    #expect(tally.check == MonsterIncubatorReplay.expected[n])
}

@Test(.needsDisc, arguments: MonsterIncubatorReplay.expectedGrid.indices)
func combatMonsterIncubatorGrid(_ part: Int) throws {
    let assets = try TestDisc.combatAssets().monsterIncubator
    var tally = MonsterIncubatorTally()
    for n in (part * 20)..<(part * 20 + 20) {
        MonsterIncubatorReplay.run(MonsterIncubatorReplay.grid(n), seed: 1514 + n, assets: assets, tally: &tally)
    }
    #expect(tally.check == MonsterIncubatorReplay.expectedGrid[part])
}
