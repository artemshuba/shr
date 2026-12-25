import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The Incubus against a Harry who walks to and fro and hits it by the clock. Times are Q12 seconds, distances native Q12
/// on the map.
///
/// EUR incubus.c and lightning.c with their sparks, chara/anim.c and chara/utils.c, and the tables of MAP7_S03.BIN and
/// BOS.ANM at ae9ba34, compiled for the host. func_800DD9D4 has just run, as the scene before the fight leaves it, and
/// func_800DD9F8 runs a second after the fight, as the scene that follows begins. The number of the case plus 1514 is the
/// seed. Every value that an update leaves goes into the checksum: phase, timers, health, flags, animation, turn, volumes,
/// attack, combo, the height that the camera looks at, the sounds with their places, every segment of every bolt, every
/// spark, and the state of the generator. Stubs: Harry's chest upright over his feet and a camera that sees everything.
struct IncubusReplay {
    static let cases: [FinaleScript] = [
        .init(player: [574_672, -426_400], tenths: 600),
        .init(
            difficulty: .hard, player: [572_208, -437_000], walk: [9000, 2000], until: 6000, damage: 16_384_000,
            period: 3000, first: 9000, tenths: 600),
        .init(
            difficulty: .easy, player: [560_000, -430_000], walk: [0, 6000], until: 9000, damage: 4_096_000,
            period: 1500, first: 2000, tenths: 600),
        .init(
            player: [572_208, -424_000], walk: [0, 9000], until: 5000, damage: 49_152_000, period: 2500, first: 4000,
            tenths: 600),
        .init(player: [590_000, -409_000], walk: [0, -8000], until: 7000, hasRounds: false, tenths: 500),
        .init(
            difficulty: .hard, player: [556_000, -399_000], walk: [7000, 0], until: 5000, damage: 81_920_000,
            period: 5000, first: 7000, hasRounds: false, dies: 80000, tenths: 600),
        .init(
            difficulty: .easy, player: [572_208, -430_000], walk: [-12000, 0], until: 8000, damage: 20_480_000,
            period: 700, first: 40000, tenths: 700),
        .init(
            player: [600_000, -440_000], walk: [-3000, 5000], until: 20000, damage: 6_144_000, period: 900, first: 1000,
            dies: 60000, tenths: 600),
    ]
    /// The reference run at 25 Hz, one checksum for each case and one for each part of the grid.
    static let expected: [UInt32] = [
        0x51ce_6e38, 0x8fce_6186, 0xb897_482a, 0xbef9_137a, 0xfd6f_b807, 0x0ab2_0b23, 0xa716_d19e, 0xa8bb_4460,
    ]
    static let expectedGrid: [UInt32] = [
        0x8b83_d6e9, 0x604f_0711, 0x9058_3a56, 0x2c69_2c4f, 0xd981_e6d9, 0x1758_66dd, 0x1266_9aee, 0x33f9_7881,
    ]
    /// Where LAST3.DMS puts the boss.
    private static let place = SIMD3(572_208, 0, -411_072)
    /// The scene follows after so many updates.
    private static let pause = 25

    /// Sides, distances, paces and hits in different rhythms.
    static func grid(_ n: Int) -> FinaleScript {
        FinaleScript(
            difficulty: [.easy, .normal, .hard][n % 3],
            player: [place.x + ((n * 1531 & 4095) - 2048) * 11, place.z + ((n * 2917 & 4095) - 2048) * 11],
            walk: [(n % 5 - 2) * 3300, (n % 7 - 3) * 2700], until: 3000 + n % 6 * 4000,
            damage: 4096 * (20 + n % 9 * 900), period: n % 4 == 3 ? 0 : 2000 + n % 8 * 1500, first: n % 10 * 3000,
            hasRounds: n % 5 != 2, dies: n % 11 == 5 ? 30000 : 0, tenths: 400)
    }

    static func run(_ script: FinaleScript, seed: Int, assets: IncubusAssets, tally: inout IncubusTally) {
        var random = CombatRandom(seed: UInt32(seed)), waits = 0
        var boss = Incubus(
            at: place, yaw: 2048, difficulty: script.difficulty, harry: script.place(at: 0), assets: assets)
        script.run { view, damage in
            waits += boss.control.phase == .hovers ? 1 : 0
            if waits == pause {
                waits += 1
                boss.die()
            }
            boss.hit(damage)
            boss.advance(view, random: &random)
            tally.add(boss, seed: random.seed)
        }
    }
}

/// The checksum of a run.
struct IncubusTally {
    private(set) var check: UInt32 = 0

    mutating func add(_ boss: Incubus, seed: UInt32) {
        var values = head(boss)
        for event in boss.events {
            switch event {
            case .play(let cue, let at, let volume), .lightning(.play(let cue, let at, let volume)):
                values += [cue.rawValue, at.x, at.y, at.z, volume]
            case .lightning(.shock): break
            }
        }
        values += FinaleScript.values(of: boss.lightning, palette: 0)
        values.append(Int(seed))

        for value in values { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
    }

    private func head(_ boss: Incubus) -> [Int] {
        let control = boss.control, playback = boss.playback, p = boss.positionQ12, hull = boss.hull
        let lightning = boss.lightning, chest = boss.pose.joint(2) &>> 4
        let shocks = boss.events.compactMap { event -> Int? in
            if case .lightning(.shock(let damage)) = event { return damage }
            return nil
        }
        return [
            control.phase.rawValue, control.step, control.timer, control.patience, control.isBeaten ? 1 : 0,
            control.health, 256 + (control.isGuarded ? 4 : 0),
            playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time, playback.alpha, playback.key,
            control.yaw, p.x, p.y, p.z, hull.top, hull.middle, hull.bottom, hull.middle,
            FinaleHull.radius, FinaleHull.radius, hull.offset.x, hull.offset.y, hull.offset.x,
            hull.offset.y, shocks.isEmpty ? -1 : 67, shocks.reduce(0, +), 0, 0, lightning.hits, lightning.sinceHit,
            lightning.lead.x, lightning.lead.y, boss.lookHeight, chest.x, chest.y, chest.z,
        ]
    }
}

@Test(.needsDisc, arguments: IncubusReplay.cases.indices)
func combatIncubus(_ n: Int) throws {
    var tally = IncubusTally()
    try IncubusReplay.run(
        IncubusReplay.cases[n], seed: 1514 + n, assets: TestDisc.combatAssets().incubus, tally: &tally)
    #expect(tally.check == IncubusReplay.expected[n])
}

@Test(.needsDisc, arguments: IncubusReplay.expectedGrid.indices)
func combatIncubusGrid(_ part: Int) throws {
    let assets = try TestDisc.combatAssets().incubus
    var tally = IncubusTally()
    for n in (part * 20)..<(part * 20 + 20) {
        IncubusReplay.run(IncubusReplay.grid(n), seed: 1514 + n, assets: assets, tally: &tally)
    }
    #expect(tally.check == IncubusReplay.expectedGrid[part])
}
