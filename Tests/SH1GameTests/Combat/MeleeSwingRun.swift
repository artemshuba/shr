import SHCore
import SH1Assets
import simd
@testable import SH1Game

/// One attack of a melee weapon on the schedule of the isolated C run, tick 0 being its first update.
///
/// The hand is 1 m above the floor and points ahead. It stands still or crosses from -0.75 to 0.75 m
/// over the window. The targets stand in the middle of the reach of the tap.
struct MeleeSwingRun {
    enum Action {
        case tap, hold, chain
    }

    struct Setup {
        var crosses = false
        var targets = 1
        /// The tick on which the targets appear.
        var appears = 0
        var awareness = PracticeTarget.Awareness.aware
        /// Blood draws random numbers, which the C run does not count. Without it the rolls match.
        var bleeds = false
        /// The targets take the cuts on the PAL poll, as in the game. Otherwise every update shows its own share.
        var takesCutsOnPoll = false
    }

    struct Tick {
        /// Random numbers in one blood particle, which is all that a hit on ``PracticeTarget`` makes.
        private static let bloodDraws = 7

        let index: Int
        let rolls, blood: Int
        /// Q12 damage by target.
        let damage: [Int]
        /// Q12 push of the first target, x and z of the original.
        let push: SIMD2<Int>
        let swings, impacts: Bool

        init(
            _ index: Int, of weapon: Weapon, draws: ArraySlice<CombatRandom.Draw>, sounds: [CombatSound],
            from before: CombatEnemyGroup, to after: CombatEnemyGroup
        ) {
            let before = before.enemies.compactMap { $0 as? PracticeTarget }
            let after = after.enemies.compactMap { $0 as? PracticeTarget }
            let push = ((after.first?.push ?? .zero) - (before.first?.push ?? .zero)) * 4096
            self.index = index
            self.push = [Int(push.x.rounded()), Int(-push.z.rounded())]
            rolls = draws.count { $0.caller == .damage }
            blood = draws.count { $0.caller == .blood } / Self.bloodDraws
            damage = zip(after, before).map { $0.takenQ12 - $1.takenQ12 }
            swings = sounds.contains { $0.sample == .attack(weapon) }
            impacts = sounds.contains { $0.sample == .impact(weapon) || $0.sample == .cue(.finish) }
        }
    }

    private static let pollRate = 25
    /// Enough for the longest attack, seconds.
    private static let limit = 6

    private(set) var ticks = [Tick]()
    /// The tick on which Harry is back to the aim.
    private(set) var aim: Int?

    var hits: [Tick] { ticks.filter { $0.rolls > 0 } }
    var push: [Int] { [ticks.reduce(0) { $0 + $1.push.x }, ticks.reduce(0) { $0 + $1.push.y }] }

    init(_ weapon: Weapon, _ action: Action, hz: Int, setup: Setup = Setup()) throws {
        let street = try combatStreet()
        let rig = Self.rig(weapon, crosses: setup.crosses)
        let reach = weapon.melee?.light.attack.range ?? MeleeSweep.Attack.drill.range
        let target = PracticeTarget(z: (reach.lowerBound + reach.upperBound) / 2, awareness: setup.awareness)

        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: 0, collision: street)
        var arms = Self.arms(weapon, action)
        var enemies = CombatEnemyGroup([])
        var field = CombatField(random: CombatRandom(seed: 1514, recording: true))

        for index in 0..<(hz * Self.limit) {
            if index == setup.appears { enemies = CombatEnemyGroup(Array(repeating: target, count: setup.targets)) }
            field.sounds = []
            field.effects = CombatEffects()
            if !setup.bleeds { Self.fill(&field.effects) }
            let before = enemies, drawn = field.random.draws?.count ?? 0

            let step = Self.step(index, hz: hz)
            arms.update(step, player: &player, field: &field)
            if arms.phase == .aiming {
                aim = index
                return
            }
            _ = arms.attack(
                step, &player, controls: [], collision: street, raiseTrace: nil, rig: rig, enemies: &enemies,
                field: &field)
            if !setup.takesCutsOnPoll || step.control > 0 { enemies.deliverCuts() }

            let draws = (field.random.draws ?? []).dropFirst(drawn)
            ticks.append(Tick(index, of: weapon, draws: draws, sounds: field.sounds, from: before, to: enemies))
        }
    }

    func total(_ target: Int = 0) -> Int {
        ticks.reduce(0) { $0 + ($1.damage.indices.contains(target) ? $1.damage[target] : 0) }
    }

    /// The exact schedule in Q12, with the polls of the PAL rate.
    private static func step(_ index: Int, hz: Int) -> CombatStep {
        let polls = index == 0 || index * pollRate / hz > (index - 1) * pollRate / hz
        return CombatStep(
            delta: (index + 1) * 4096 / hz - index * 4096 / hz, control: polls ? 4096 / pollRate : 0)
    }

    /// Harry at the ready key, about to start the attack.
    private static func arms(_ weapon: Weapon, _ action: Action) -> WeaponController {
        let ready = weapon.melee?.ready.keys.upperBound ?? 583
        var arms = WeaponController(rules: CombatRules())
        arms.hold(weapon)
        arms.track = WeaponTrack(.ready, weapon: weapon, key: ready)
        arms.track?.seek(ready)
        arms.enter(action == .hold ? .heavy : .swing)
        arms.action.chains = action == .chain
        return arms
    }

    private static func rig(_ weapon: Weapon, crosses: Bool) -> CombatRig {
        CombatRig(
            body: { _ in BodyVolume(center: .zero, bottom: 0, top: 0, radius: 0) },
            foot: { _, _ in MeleeLine(hand: .zero, direction: [0, 0, -1]) },
            grip: { _, _, pose, _, _, _ in
                let x = crosses ? pose.map { Self.crossing(weapon, $0) } ?? 0 : 0
                let hand = SIMD3<Float>(Float(x) / 4096, 1, 0)
                return (hand, hand + [0, 0, -1])
            })
    }

    /// The x of the crossing hand by the time of the animation, in the Q8 steps of a joint.
    private static func crossing(_ weapon: Weapon, _ pose: PoseSample) -> Int {
        let time = pose.frame * 4096 + Int(pose.fraction * 4096)
        let rows: [(start: Int, attack: MeleeSweep.Attack)]
        if let melee = weapon.melee {
            rows = [melee.light, melee.heavy, melee.follow].map { ($0.clip.keys.lowerBound, $0.attack) }
        } else {
            rows = [(584, .drill)]
        }
        // The rows do not overlap, so the last one that has begun is playing.
        guard let row = rows.filter({ $0.start * 4096 <= time }).max(by: { $0.start < $1.start }) else { return -3072 }

        let start = row.attack.window.lowerBound * 4096, end = row.attack.window.upperBound * 4096
        let at = min(end, max(start, time - row.start * 4096))
        return (-3072 + 6144 * (at - start) / (end - start)) & ~15
    }

    /// Leaves no room for blood.
    private static func fill(_ effects: inout CombatEffects) {
        var random = CombatRandom()
        while effects.activeCount < 200 { effects.smoke(at: .zero, weapon: .shotgun, random: &random) }
    }
}
