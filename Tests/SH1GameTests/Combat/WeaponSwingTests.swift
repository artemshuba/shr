import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// How a swing starts. The follow-through comes from a second press during the light swing.
private enum Press {
    case tap, hold, chain
}

/// A run of updates that check for hits, counted from the first one after the raised pose, with the share of the
/// damage that its first, its middle and its last updates deal.
private struct HitRun {
    let updates: ClosedRange<Int>
    let first, middle, last: Int
    private var idleUpdates = 0

    init(_ updates: ClosedRange<Int>, _ first: Int = 4096, _ middle: Int = 4096, _ last: Int = 4096) {
        self.updates = updates
        self.first = first
        self.middle = middle
        self.last = last
    }

    /// The first updates of the run check without any damage.
    func idle(for updates: Int) -> Self {
        var run = self
        run.idleUpdates = updates
        return run
    }

    func share(at update: Int) -> Int {
        if update < updates.lowerBound + idleUpdates { return 0 }

        return update == updates.lowerBound ? first : update == updates.upperBound ? last : middle
    }
}

// The original's own code, compiled from the pinned revision, with the hit check stubbed to never hit: the request in
// player_control.c 3029–3044, HARRY_WEAPON_ANIM_INFOS, Anim_BlendLinear, Anim_PlayOnce, Combat_AttackPerform and
// Combat_AttackUpdate. Q12 delta 164 is one PAL update, 34 is one of 120 Hz.
private let swings: [(weapon: Weapon, press: Press, delta: Int, runs: [HitRun])] = [
    (.knife, .tap, 34, [HitRun(25...47, 64, 45, 8)]),
    (.knife, .tap, 164, [HitRun(6...10, 288, 218, 80)]),
    (.knife, .hold, 34, [HitRun(2...26, 42, 42, 4)]),
    (.knife, .hold, 164, [HitRun(1...5, 205, 205, 204)]),
    (.knife, .chain, 34, [HitRun(25...47, 64, 45, 8), HitRun(58...87, 50, 34, 22)]),
    (.knife, .chain, 164, [HitRun(6...10, 288, 218, 80), HitRun(14...19, 236, 164, 132)]),
    (.pipe, .tap, 34, [HitRun(45...68)]),
    (.pipe, .tap, 164, [HitRun(10...14)]),
    (.pipe, .hold, 34, [HitRun(60...88)]),
    (.pipe, .hold, 164, [HitRun(13...18)]),
    (.pipe, .chain, 34, [HitRun(45...68), HitRun(109...131)]),
    (.pipe, .chain, 164, [HitRun(10...14), HitRun(24...28)]),
    (.hammer, .tap, 34, [HitRun(49...75)]),
    (.hammer, .tap, 164, [HitRun(11...16)]),
    (.hammer, .hold, 34, [HitRun(68...100)]),
    (.hammer, .hold, 164, [HitRun(15...21)]),
    (.hammer, .chain, 34, [HitRun(49...75), HitRun(109...138)]),
    (.hammer, .chain, 164, [HitRun(11...16), HitRun(25...30)]),
    (.katana, .tap, 34, [HitRun(2...47, 22, 22, 4)]),
    (.katana, .tap, 164, [HitRun(1...10, 109, 109, 40)]),
    (.katana, .hold, 34, [HitRun(36...64, 44, 35, 22)]),
    (.katana, .hold, 164, [HitRun(8...13, 172, 170, 168)]),
    // At 25 Hz the second clip takes the attack over in the middle of its window and loses the first interval. At 120 Hz
    // the link of the original's code is long enough to end the attack, and SHR keeps what 25 Hz does.
    (.katana, .chain, 34, [HitRun(2...32, 22, 22, 22), HitRun(50...87, 0, 27, 19).idle(for: 5)]),
    (.katana, .chain, 164, [HitRun(1...7, 109, 109, 109), HitRun(12...19, 0, 131, 121)]),
    (.axe, .tap, 34, [HitRun(39...56, 105, 56, 12)]),
    (.axe, .tap, 164, [HitRun(9...12, 412, 273, 65)]),
    (.axe, .hold, 34, [HitRun(39...62, 79, 42, 10)]),
    (.axe, .hold, 164, [HitRun(9...13, 309, 205, 100)]),
    (.axe, .chain, 34, [HitRun(39...56, 105, 56, 12), HitRun(73...99, 61, 38, 6)]),
    (.axe, .chain, 164, [HitRun(9...12, 412, 273, 65), HitRun(17...22, 226, 184, 60)]),
]

// A blade cuts everything in its way on every update of its window. The updates and the damage of each are the
// original's.
@Test func combatBladeSwings() throws {
    for swing in swings where swing.weapon != .pipe && swing.weapon != .hammer {
        let run = try SwingRun(swing.weapon, swing.press, delta: swing.delta) { _ in true }
        let name = "\(swing.weapon) \(swing.press) \(swing.delta)"
        let checks = swing.runs.flatMap(\.updates)
        #expect(run.updates.indices.filter { !run.updates[$0].rolls.isEmpty } == checks, "\(name)")
        // The katana's second swing goes on with the enemy that the first one has struck.
        #expect(run.impacts == (swing.weapon == .katana ? 1 : swing.runs.count), "\(name)")

        let attacks = try #require(swing.weapon.melee).attacks(swing.press)
        for (hits, attack) in zip(swing.runs, attacks) {
            for index in hits.updates {
                // One contact for each quarter of the line's way.
                let update = run.updates[index]
                let damage = update.rolls.reduce(0) { sum, roll in
                    sum + (attack.damage * ((18432 - roll) / 4) * hits.share(at: index)) >> 12
                }
                #expect(update.rolls.count == 4 && update.taken == damage, "\(name) \(index)")
            }
        }
    }
}

// A blunt weapon stops at the first enemy. One that steps into its way at the last check is still hit, and one that
// comes an update later is not.
@Test func combatBluntSwings() throws {
    for swing in swings where swing.weapon == .pipe || swing.weapon == .hammer {
        let name = "\(swing.weapon) \(swing.press) \(swing.delta)"
        func hits(from update: Int) throws -> [Int] {
            let run = try SwingRun(swing.weapon, swing.press, delta: swing.delta) { $0 >= update }
            return run.updates.indices.filter { run.updates[$0].taken > 0 }
        }

        #expect(try hits(from: 0) == swing.runs.map(\.updates.lowerBound), "\(name)")
        for (index, run) in swing.runs.enumerated() {
            let later = swing.runs.dropFirst(index + 1).map(\.updates.lowerBound)
            #expect(try hits(from: run.updates.upperBound) == [run.updates.upperBound] + later, "\(name)")
            #expect(try hits(from: run.updates.upperBound + 1) == later, "\(name)")
        }
    }
}

extension MeleeWeapon {
    fileprivate func attacks(_ press: Press) -> [MeleeSweep.Attack] {
        switch press {
        case .tap: [light.attack]
        case .hold: [heavy.attack]
        case .chain: [light.attack, follow.attack]
        }
    }
}

/// One swing at a still enemy, update by update.
private struct SwingRun {
    struct Update {
        let rolls: [Int]
        let taken: Int
    }

    private static let blockPosition = SIMD3<Float>(0, 0, 0.6)
    private static let awayPosition = SIMD3<Float>(0, 0, 20)
    /// Updates of 120 Hz between two polls.
    private static let slowPoll = 5
    private static let palDelta = 164
    /// Polls before the attack, enough to raise any weapon.
    private static let raisePolls = 40

    private(set) var updates = [Update]()
    private(set) var impacts = 0

    init(_ weapon: Weapon, _ press: Press, delta: Int, isInTheWay: (Int) -> Bool) throws {
        let street = try combatStreet()
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: .pi, collision: street)
        var arms = WeaponController(rules: CombatRules())
        var field = CombatField(random: CombatRandom(recording: true))
        let interval = delta == Self.palDelta ? 1 : Self.slowPoll
        func key(_ key: CombatKey, _ down: Bool) {
            arms.input.set(key, down: down, phase: arms.phase, reacting: false, finishing: false)
        }

        key(.select(weapon), true)
        key(.aim, true)
        // The update that enters the swing still shows the raised pose.
        var entry: Int?
        for tick in 0..<(interval * Self.raisePolls * 4) {
            let poll = tick % interval == 0
            if poll, tick >= interval * Self.raisePolls {
                if press == .hold {
                    key(.attack, arms.phase != .heavy)
                } else if tick == interval * Self.raisePolls || press == .chain && arms.phase == .swing {
                    key(.attack, true)
                    key(.attack, false)
                }
            }

            let index = entry.map { tick - $0 - 1 }
            let isHere = index.map(isInTheWay) ?? false
            var enemies = CombatEnemyGroup([ChoppingBlock(isHere ? Self.blockPosition : Self.awayPosition)])
            let step = CombatStep(delta: delta, control: poll ? delta * interval : 0)
            let drawn = field.random.draws?.count ?? 0
            field.sounds = []
            arms.input.trigger.sample(poll: poll, aimedGun: false)
            arms.update(step, player: &player, field: &field)
            arms.attackInPlace(
                step, &player, collision: street, rig: RangeFixture.rig(), enemies: &enemies, field: &field)
            enemies.deliverCuts()

            if entry == nil, arms.phase.isSwing { entry = tick }
            guard index != nil else { continue }
            if !arms.phase.isSwing { break }

            let draws = (field.random.draws ?? []).dropFirst(drawn)
            updates.append(
                Update(
                    rolls: draws.filter { $0.caller == .damage }.map { ((($0.value * 2) ^ $0.value) >> 3) & 4095 },
                    taken: (enemies.enemies[0] as? ChoppingBlock)?.takenQ12 ?? 0))
            impacts += field.sounds.count { $0.sample == .impact(weapon) }
        }
    }
}

/// Player_CombatStateUpdate 4532–4541 stops Harry for the heavy weapons alone. With the others he walks on while he
/// swings.
@Test(arguments: [(Weapon.knife, true), (.axe, true), (.pipe, false), (.hammer, false), (.katana, false)])
func onlyHeavyWeaponsStopHarry(weapon: Weapon, walksOn: Bool) throws {
    var f = RangeFixture(distance: 25, street: try combatStreet())
    f.player.place(at: .zero, facing: 0, collision: f.collision)
    f.tap(.select(weapon))
    f.scene.key(.aim, down: true)
    var start = SIMD3<Float>.zero, travel: Float = 0
    for update in 1...45 {
        if update == 33 { f.scene.key(.attack, down: true) }
        f.scene.tick(
            CombatStep(vCount: 625), player: &f.player, controls: update > 16 ? [.forward] : [], running: false,
            collision: f.collision)
        if update == 37 { start = f.player.position }
        if f.scene.phase.isSwing { travel = simd_distance(start, f.player.position) }
    }
    // The katana carries him forward by itself.
    if weapon != .katana { #expect(walksOn ? travel > 0.25 : travel < 0.02, "\(travel)") }
    #expect(weapon.stopsToStrike == !walksOn)
}

/// A demo needs the presses as the original reads them: they count on the poll that finds them, and never wait.
@Test func onlyThePlayersPressesWait() {
    for waits in [true, false] {
        var trigger = CombatTrigger()
        trigger.keepsPresses = waits
        trigger.set(true, queue: true)
        #expect(trigger.requested == waits)
        trigger.set(false, queue: true)
        var requests = [Bool]()
        for _ in 1...4 {
            trigger.sample(poll: true, aimedGun: false)
            requests.append(trigger.requested)
        }
        #expect(requests.last == waits && requests.contains(true))

        var input = WeaponInput()
        input.trigger.keepsPresses = waits
        input.release()
        #expect(input.trigger.keepsPresses == waits)
    }
}
