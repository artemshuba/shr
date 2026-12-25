import SHCore
import SH1Assets
import Testing
@testable import SH1Game

/// What the C does with one attack. Ticks count from the first update of the swing.
struct MeleeSwingCase {
    let weapon: Weapon
    let action: MeleeSwingRun.Action
    let hz: Int
    /// The updates that check for contacts, for the swing and its follow-up.
    let checks: [ClosedRange<Int>]
    /// The update that returns to the aim.
    let aim: Int
    /// The first contacts, which sound.
    let impacts: [Int]
    /// Q12 damage of two targets that a still hand always touches, and the push along z.
    let damage: [Int]
    let push: Int
    /// The updates with contacts of a hand that crosses one target, its rolls, damage and push.
    let crossing: [ClosedRange<Int>]
    let rolls: Int
    let crossingDamage: Int
    let crossingPush: [Int]

    var isSlash: Bool { weapon != .pipe && weapon != .hammer }

    init(
        _ weapon: Weapon, _ action: MeleeSwingRun.Action, hz: Int, checks: [ClosedRange<Int>], aim: Int, impacts: [Int],
        damage: [Int], push: Int, crossing: [ClosedRange<Int>], rolls: Int, crossingDamage: Int, crossingPush: [Int]
    ) {
        self.weapon = weapon
        self.action = action
        self.hz = hz
        self.checks = checks
        self.aim = aim
        self.impacts = impacts
        self.damage = damage
        self.push = push
        self.crossing = crossing
        self.rolls = rolls
        self.crossingDamage = crossingDamage
        self.crossingPush = crossingPush
    }
}

// ae9ba34 EUR, isolated: Player_CombatAnimUpdate in player_control.c, Anim_PlayOnce and
// Anim_BlendLinear, Combat_AttackPerform, Combat_AttackUpdate, Combat_AttackCleanup,
// Combat_MeleeHitCheck and Combat_HitApply in combat.c, with the rows of weapon_data.c and
// weapon_anim_data.h. The schedule is an exact 25 or 120 Hz in Q12. Harry starts at the ready key
// and the seed is 1514. The geometry is clear, and sound, vibration and blood are only counted.
// Targets are cylinders of radius 512 and Q12 height 1024 around the hand.
//
// The chainsaw and the drill are cold, so they push and deal nothing.
private let swingCases = [
    MeleeSwingCase(
        .knife, .tap, hz: 25, checks: [6...10], aim: 26, impacts: [6],
        damage: [522003, 515404], push: 0,
        crossing: [6...8], rolls: 12, crossingDamage: 359438, crossingPush: [0, 0]),
    MeleeSwingCase(
        .knife, .tap, hz: 120, checks: [25...46], aim: 122, impacts: [25],
        damage: [521665, 526680], push: 0,
        crossing: [30...41], rolls: 45, crossingDamage: 258908, crossingPush: [0, 0]),
    MeleeSwingCase(
        .knife, .hold, hz: 25, checks: [1...5], aim: 19, impacts: [1],
        damage: [483716, 475800], push: 0,
        crossing: [2...4], rolls: 7, crossingDamage: 166382, crossingPush: [0, 0]),
    MeleeSwingCase(
        .knife, .hold, hz: 120, checks: [2...26], aim: 87, impacts: [2],
        damage: [479923, 484089], push: 0,
        crossing: [9...18], rolls: 35, crossingDamage: 173318, crossingPush: [0, 0]),
    MeleeSwingCase(
        .knife, .chain, hz: 25, checks: [6...10, 14...19], aim: 36, impacts: [6, 14],
        damage: [1046305, 1052032], push: 0,
        crossing: [6...8, 15...17], rolls: 23, crossingDamage: 587805, crossingPush: [0, 0]),
    MeleeSwingCase(
        .knife, .chain, hz: 120, checks: [25...46, 57...86], aim: 162, impacts: [25, 57],
        damage: [1054913, 1053980], push: 0,
        crossing: [30...41, 65...77], rolls: 97, crossingDamage: 489114, crossingPush: [0, 0]),
    MeleeSwingCase(
        .pipe, .tap, hz: 25, checks: [10...14], aim: 29, impacts: [10],
        damage: [288960, 273280], push: 4096,
        crossing: [11...11], rolls: 1, crossingDamage: 288960, crossingPush: [308, 4096]),
    MeleeSwingCase(
        .pipe, .tap, hz: 120, checks: [45...67], aim: 135, impacts: [45],
        damage: [288960, 273280], push: 4096,
        crossing: [50...50], rolls: 1, crossingDamage: 288960, crossingPush: [256, 4096]),
    MeleeSwingCase(
        .pipe, .hold, hz: 25, checks: [14...19], aim: 30, impacts: [14],
        damage: [371520, 351360], push: 4096,
        crossing: [14...14], rolls: 1, crossingDamage: 371520, crossingPush: [0, 4096]),
    MeleeSwingCase(
        .pipe, .hold, hz: 120, checks: [60...88], aim: 142, impacts: [60],
        damage: [371520, 351360], push: 4096,
        crossing: [67...67], rolls: 1, crossingDamage: 371520, crossingPush: [224, 4096]),
    MeleeSwingCase(
        .pipe, .chain, hz: 25, checks: [10...14, 24...28], aim: 48, impacts: [10, 24],
        damage: [488910, 459230], push: 8192,
        crossing: [11...11, 25...25], rolls: 2, crossingDamage: 484160, crossingPush: [636, 8192]),
    MeleeSwingCase(
        .pipe, .chain, hz: 120, checks: [45...67, 108...129], aim: 220, impacts: [45, 108],
        damage: [488910, 459230], push: 8192,
        crossing: [50...50, 113...113], rolls: 2, crossingDamage: 484160, crossingPush: [528, 8192]),
    MeleeSwingCase(
        .hammer, .tap, hz: 25, checks: [11...16], aim: 32, impacts: [11],
        damage: [1155840, 1093120], push: 4099,
        crossing: [12...12], rolls: 1, crossingDamage: 1155840, crossingPush: [457, 4077]),
    MeleeSwingCase(
        .hammer, .tap, hz: 120, checks: [49...75], aim: 149, impacts: [49],
        damage: [1155840, 1093120], push: 4099,
        crossing: [56...56], rolls: 1, crossingDamage: 1155840, crossingPush: [93, 4099]),
    MeleeSwingCase(
        .hammer, .hold, hz: 25, checks: [15...21], aim: 34, impacts: [15],
        damage: [1486080, 1405440], push: 5123,
        crossing: [16...16], rolls: 1, crossingDamage: 1486080, crossingPush: [708, 5096]),
    MeleeSwingCase(
        .hammer, .hold, hz: 120, checks: [68...100], aim: 161, impacts: [68],
        damage: [1486080, 1405440], push: 5123,
        crossing: [76...76], rolls: 1, crossingDamage: 1486080, crossingPush: [150, 5123]),
    MeleeSwingCase(
        .hammer, .chain, hz: 25, checks: [11...16, 25...30], aim: 50, impacts: [11, 25],
        damage: [1955640, 1836920], push: 8198,
        crossing: [12...12, 26...26], rolls: 2, crossingDamage: 1936640, crossingPush: [660, 8176]),
    MeleeSwingCase(
        .hammer, .chain, hz: 120, checks: [49...75, 108...137], aim: 228, impacts: [49, 108],
        damage: [1955640, 1836920], push: 8198,
        crossing: [56...56, 116...116], rolls: 2, crossingDamage: 1936640, crossingPush: [223, 8198]),
    MeleeSwingCase(
        .katana, .tap, hz: 25, checks: [1...10], aim: 17, impacts: [1],
        damage: [3993835, 4021436], push: 0,
        crossing: [3...7], rolls: 16, crossingDamage: 1678200, crossingPush: [0, 0]),
    MeleeSwingCase(
        .katana, .tap, hz: 120, checks: [2...46], aim: 77, impacts: [2],
        damage: [3962528, 3963041], push: 0,
        crossing: [14...34], rolls: 78, crossingDamage: 1697592, crossingPush: [0, 0]),
    MeleeSwingCase(
        .katana, .hold, hz: 25, checks: [8...13], aim: 18, impacts: [8],
        damage: [4034195, 3971960], push: 0,
        crossing: [9...12], rolls: 11, crossingDamage: 1786181, crossingPush: [0, 0]),
    MeleeSwingCase(
        .katana, .hold, hz: 120, checks: [36...64], aim: 84, impacts: [36],
        damage: [4016072, 4028738], push: 0,
        crossing: [43...56], rolls: 50, crossingDamage: 1723551, crossingPush: [0, 0]),
    MeleeSwingCase(
        .katana, .chain, hz: 25, checks: [1...7, 12...19], aim: 30, impacts: [1],
        damage: [6639009, 6672208], push: 0,
        crossing: [3...7, 14...17], rolls: 29, crossingDamage: 3352568, crossingPush: [0, 0]),
    // SHR does not follow the C in the katana's chain at 120 Hz. See combatKatanaLink.
    MeleeSwingCase(
        .axe, .tap, hz: 25, checks: [9...12], aim: 25, impacts: [9],
        damage: [960580, 943545], push: 0,
        crossing: [9...10], rolls: 8, crossingDamage: 629583, crossingPush: [0, 0]),
    MeleeSwingCase(
        .axe, .tap, hz: 120, checks: [38...56], aim: 117, impacts: [38],
        damage: [961097, 967790], push: 0,
        crossing: [43...50], rolls: 27, crossingDamage: 353484, crossingPush: [0, 0]),
    MeleeSwingCase(
        .axe, .hold, hz: 25, checks: [9...13], aim: 25, impacts: [9],
        damage: [1086375, 1067904], push: 0,
        crossing: [9...11], rolls: 12, crossingDamage: 741523, crossingPush: [0, 0]),
    MeleeSwingCase(
        .axe, .hold, hz: 120, checks: [38...61], aim: 117, impacts: [38],
        damage: [1079938, 1089264], push: 0,
        crossing: [44...55], rolls: 42, crossingDamage: 468636, crossingPush: [0, 0]),
    MeleeSwingCase(
        .axe, .chain, hz: 25, checks: [9...12, 17...22], aim: 37, impacts: [9, 17],
        damage: [1600529, 1589328], push: 0,
        crossing: [9...10, 18...20], rolls: 16, crossingDamage: 857522, crossingPush: [0, 0]),
    MeleeSwingCase(
        .axe, .chain, hz: 120, checks: [38...56, 73...98], aim: 166, impacts: [38, 73],
        damage: [1609364, 1615627], push: 0,
        crossing: [43...50, 80...90], rolls: 66, crossingDamage: 589377, crossingPush: [0, 0]),
    MeleeSwingCase(
        .chainsaw, .tap, hz: 25, checks: [12...20], aim: 34, impacts: [12],
        damage: [0, 0], push: 1000,
        crossing: [13...18], rolls: 18, crossingDamage: 0, crossingPush: [45, 495]),
    MeleeSwingCase(
        .chainsaw, .tap, hz: 120, checks: [54...96], aim: 157, impacts: [54],
        damage: [0, 0], push: 880,
        crossing: [64...85], rolls: 86, crossingDamage: 0, crossingPush: [0, 442]),
    MeleeSwingCase(
        .chainsaw, .hold, hz: 25, checks: [11...24], aim: 30, impacts: [11],
        damage: [0, 0], push: 1008,
        crossing: [13...20], rolls: 28, crossingDamage: 0, crossingPush: [14, 504]),
    MeleeSwingCase(
        .chainsaw, .hold, hz: 120, checks: [47...114], aim: 137, impacts: [47],
        damage: [0, 0], push: 808,
        crossing: [63...97], rolls: 135, crossingDamage: 0, crossingPush: [0, 405]),
    MeleeSwingCase(
        .chainsaw, .chain, hz: 25, checks: [12...20, 30...38], aim: 49, impacts: [12, 30],
        damage: [0, 0], push: 2004,
        crossing: [13...18, 31...35], rolls: 36, crossingDamage: 0, crossingPush: [90, 990]),
    MeleeSwingCase(
        .chainsaw, .chain, hz: 120, checks: [54...96, 134...176], aim: 228, impacts: [54, 134],
        damage: [0, 0], push: 1760,
        crossing: [64...85, 143...165], rolls: 172, crossingDamage: 0, crossingPush: [0, 884]),
    MeleeSwingCase(
        .drill, .tap, hz: 25, checks: [6...11], aim: 15, impacts: [6],
        damage: [0, 0], push: 4092,
        crossing: [6...9], rolls: 15, crossingDamage: 0, crossingPush: [246, 2987]),
    MeleeSwingCase(
        .drill, .tap, hz: 120, checks: [23...52], aim: 68, impacts: [23],
        damage: [0, 0], push: 4092,
        crossing: [29...44], rolls: 60, crossingDamage: 0, crossingPush: [30, 2048]),
]

@Test(arguments: swingCases)
func combatSwings(swing: MeleeSwingCase) throws {
    let checks = swing.checks.flatMap { Array($0) }
    let still = try MeleeSwingRun(swing.weapon, swing.action, hz: swing.hz, setup: .init(targets: 2))
    #expect(still.aim == swing.aim)
    #expect([still.total(0), still.total(1)] == swing.damage)
    #expect(still.push == [0, swing.push])
    // A slash goes on after a contact. A blunt strike ends there.
    #expect(still.hits.map(\.index) == (swing.isSlash ? checks : swing.checks.map(\.lowerBound)))
    #expect(still.hits.allSatisfy { $0.rolls == (swing.isSlash ? 8 : 2) })
    if !swing.weapon.isGasPowered {
        #expect(still.ticks.first(where: \.swings)?.index == checks.first)
    }

    #expect(still.ticks.filter(\.impacts).map(\.index) == swing.impacts)

    let crossing = try MeleeSwingRun(swing.weapon, swing.action, hz: swing.hz, setup: .init(crosses: true))
    #expect(crossing.hits.map(\.index) == swing.crossing.flatMap { Array($0) })
    #expect(crossing.hits.reduce(0) { $0 + $1.rolls } == swing.rolls)
    #expect(crossing.total() == swing.crossingDamage)
    #expect(crossing.push == swing.crossingPush)

    // The update that reaches the end of the window checks for the last time.
    for (index, window) in swing.checks.enumerated() {
        let next = swing.checks.dropFirst(index + 1).first?.lowerBound
        for (appears, first) in [(window.upperBound, window.upperBound), (window.upperBound + 1, next)] {
            let late = try MeleeSwingRun(swing.weapon, swing.action, hz: swing.hz, setup: .init(appears: appears))
            #expect(late.hits.first?.index == first, "appears on \(appears)")
        }
    }
}

// The same C runs, update by update. A slash deals its share of the damage by the time that passed.
@Test func combatSlashShares() throws {
    let knife = try MeleeSwingRun(.knife, .tap, hz: 25)
    #expect(knife.hits.map(\.index) == Array(6...10))
    #expect(knife.hits.map { $0.damage[0] } == [142963, 108659, 107816, 111898, 40595])

    let axe = try MeleeSwingRun(.axe, .chain, hz: 25)
    #expect(
        axe.hits.map { $0.damage[0] } == [
            378367, 251216, 249266, 63490, 139412, 114816, 119455, 120331, 112453, 37759,
        ])

    let smooth = try MeleeSwingRun(.knife, .tap, hz: 120)
    #expect(
        smooth.hits.prefix(8).map { $0.damage[0] } == [33990, 22428, 22254, 23097, 23054, 22937, 23735, 23910])
    #expect(smooth.total() == 520829)
}

// CharaFlag_Hit in Combat_HitApply. The C deals four times the damage while the target is unaware.
// A target that notices Harry on its own update takes that for the first update only.
//
// At 120 Hz that update is a fifth of one in the original, which would take most of the surprise away.
// SHR hands over the cuts on the PAL poll, so the target notices Harry there. That is not a value of
// the C at 120 Hz.
@Test func combatSlashSurprise() throws {
    let unaware = try MeleeSwingRun(.knife, .tap, hz: 25, setup: .init(awareness: .unaware))
    #expect(unaware.total() == 2_047_761 && unaware.hits.first?.damage == [571858])
    #expect(try MeleeSwingRun(.knife, .tap, hz: 120, setup: .init(awareness: .unaware)).total() == 2_083_443)

    let caught = try MeleeSwingRun(.knife, .tap, hz: 25, setup: .init(awareness: .notices, takesCutsOnPoll: true))
    #expect(caught.hits.map { $0.damage[0] } == [571858, 108659, 107816, 111898, 40595])

    func blows(_ awareness: PracticeTarget.Awareness) throws -> [Int] {
        let run = try MeleeSwingRun(
            .knife, .tap, hz: 120, setup: .init(awareness: awareness, takesCutsOnPoll: true))
        return run.ticks.map { $0.damage.first ?? 0 }.filter { $0 > 0 }
    }
    let aware = try blows(.aware), smooth = try blows(.notices)
    #expect(aware.count == smooth.count)
    for (index, pair) in zip(smooth, aware).enumerated() {
        let ratio = Double(pair.0) / Double(pair.1)
        #expect(abs(ratio - (index == 0 ? 4 : 1)) < 0.001, "blow \(index)")
    }
}

// Every contact bleeds in the C: 20 for a tap of the knife at 25 Hz, 88 at 120 Hz. SHR bleeds on the
// first update after a PAL poll, which keeps the amount of the original. See combatGasBlood.
@Test(arguments: [
    (Weapon.knife, MeleeSwingRun.Action.tap, 20), (.knife, .hold, 20), (.katana, .tap, 40), (.katana, .hold, 24),
    (.axe, .tap, 16), (.axe, .hold, 20),
])
func combatSlashBlood(weapon: Weapon, action: MeleeSwingRun.Action, blood: Int) throws {
    let original = try MeleeSwingRun(weapon, action, hz: 25, setup: .init(bleeds: true))
    let smooth = try MeleeSwingRun(weapon, action, hz: 120, setup: .init(bleeds: true))
    #expect(original.ticks.reduce(0) { $0 + $1.blood } == blood)
    #expect(abs(smooth.ticks.reduce(0) { $0 + $1.blood } - blood) <= 4)
}

// The katana's follow-up starts while the window of its first swing is open. Its link takes 0.01 s,
// less than one update at up to 100 Hz, so the C goes on with the same attack: the second blow on an
// enemy has no impact sound, and its first check has no time to share out. At 120 Hz the C sees
// the link, drops the attack and starts again on update 49. SHR goes on there too, as the original does.
@Test func combatKatanaLink() throws {
    let original = try MeleeSwingRun(.katana, .chain, hz: 25)
    let resumed = try #require(original.hits.first { $0.index == 12 })
    #expect(resumed.rolls == 4 && resumed.damage == [0])
    #expect(original.hits.first { $0.index == 13 }?.damage == [500395])

    let smooth = try MeleeSwingRun(.katana, .chain, hz: 120)
    #expect(smooth.ticks.filter(\.impacts).map(\.index) == [2])
    #expect(smooth.hits.first { $0.index > 31 }?.damage == [0])

    for (hz, first) in [(25, 12), (120, 48)] {
        // An enemy that the first swing missed sounds on the second.
        let late = try MeleeSwingRun(.katana, .chain, hz: hz, setup: .init(appears: hz * 2 / 5))
        #expect(late.ticks.filter(\.impacts).map(\.index) == [first])
    }
}
