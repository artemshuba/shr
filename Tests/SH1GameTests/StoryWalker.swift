import SHCore
import SH1TestSupport
import simd
@testable import SH1Assets
@testable import SH1Game

/// Somebody who plays the story in a hurry: goes to a place at once, presses through what a scene shows, and hits a boss
/// as soon as anything can.
struct StoryWalker {
    /// The pictures of the test in a second, and those between two presses.
    private static let rate = 30, pressInterval = 4
    /// Q12. A boss needs several of them.
    private static let blow = 400 * 4096, padlockBlow = 4096
    /// The attack of a gun.
    private static let weapon = 32

    var world: World
    /// Answers the riddle that is on.
    var solver: StorySolver?
    /// Whether the names of the people who have made the game have rolled by.
    var hasSeenNames = false
    /// What Harry has brought into this map. Some maps take a flag away as he comes.
    var arrivalFlags = Set<Int>()
    private var pictures = 0

    init(
        _ location: Location, at place: SIMD2<Float>, flags: Set<Int> = [], items: [Int] = [],
        difficulty: CombatDifficulty = .normal
    ) throws {
        var belongings = Belongings(), condition = StoryCondition()
        for item in items { belongings.take(StoryItem(rawValue: item), count: 1) }
        condition.isFlashlightOn = true
        var save = StorySave(flags: flags, position: place, yaw: 0, belongings: belongings, condition: condition)
        save.playthrough.difficulty = difficulty
        world = World(
            map: try TestDisc.map(location), combatAssets: try TestDisc.combatAssets(), isPractice: false,
            arrival: save)
    }

    var flags: Set<Int> { world.events.flags }

    /// Whoever fights Harry with a scene of its own.
    var boss: (any CombatEnemy)? {
        world.encounter?.scene.enemies.first { $0 is any SceneBoss || $0 is SplitHead }
    }

    /// Whether Harry has what heals Cybil, and she is here to fight him.
    var canRescue: Bool {
        boss is MonsterCybil && world.belongings.counts[.unknownLiquid, default: 0] > 0
    }

    /// Goes on until something has happened.
    ///
    /// - Parameter fights: Whether it hits a boss.
    /// - Returns: Whether it has happened in time, in seconds.
    @discardableResult
    mutating func play(for seconds: Int, fights: Bool = false, until isDone: (StoryWalker) -> Bool) -> Bool {
        for _ in 0..<(seconds * Self.rate) {
            if isDone(self) { return true }

            if world.script != nil && pictures.isMultiple(of: Self.pressInterval) { world.interact() }
            if fights { hitBoss() }
            // The boss may not end the test first.
            world.encounter?.scene.injury.recover(to: PlayerInjury.fullHealth, healing: 0)
            world.advance(seconds: 1 / Double(Self.rate), controls: [], running: false)
            pictures += 1
        }
        return isDone(self)
    }

    /// Reads the results after the names, and does not save the next game.
    mutating func leaveResults() {
        // The fades between the steps take less than this.
        let pause = Self.rate / 2
        for button in [MenuButton.enter, .right, .enter] {
            play(for: 1) { _ in false }
            world.menuKey(button, down: true)
            for _ in 0..<pause { world.advance(seconds: 1 / Double(Self.rate), controls: [], running: false) }
            world.menuKey(button, down: false)
        }
        play(for: 1) { $0.world.end != nil }
    }

    /// A picture of the way through the story, on which nobody but a boss may stop Harry.
    mutating func tick(_ controls: Set<Control> = []) {
        lightUp()
        var held = controls
        if let answer = solver?.controls(in: &world, picture: pictures) {
            held = answer
        } else if world.cursor != nil {
            // A riddle that Harry cannot solve yet.
            if pictures.isMultiple(of: Self.pressInterval) { world.decline() }
        } else if world.script != nil && pictures.isMultiple(of: Self.pressInterval) {
            // A question needs time to show the answer that is on.
            let asks = world.question?.prompt.answers != nil
            if !asks || pictures.isMultiple(of: 2 * Self.pressInterval) { world.interact() }
        }
        breakPadlock()
        clearWay()
        hitBoss()
        world.encounter?.scene.injury.recover(to: PlayerInjury.fullHealth, healing: 0)
        world.advance(seconds: 1 / Double(Self.rate), controls: held, running: false)
        pictures += 1
    }

    /// Nothing can be found in the dark.
    private mutating func lightUp() {
        guard !world.isLit, world.script == nil, pictures.isMultiple(of: 2 * Self.pressInterval),
            world.encounter?.scene.condition.isFlashlightOn == false
        else { return }

        world.toggleFlashlight()
    }

    private mutating func breakPadlock() {
        guard world.script == nil else { return }

        world.encounter?.scene.isArmed = true
        let blow = EnemyDamage(amountQ12: Self.padlockBlow, attack: Self.weapon, heading: 0, impulse: .zero)
        world.encounter?.scene.direct(Padlock.self) { $0.take(blow) }
    }

    private mutating func clearWay() {
        for (slot, enemy) in (world.encounter?.scene.enemies ?? []).enumerated()
        where !(enemy is any SceneBoss || enemy is SplitHead || enemy is AbsentEnemy || enemy is Padlock) {
            world.encounter?.scene.put(AbsentEnemy(), in: slot)
        }
    }

    private mutating func hitBoss() {
        guard world.script == nil, !canRescue, let boss, boss.healthQ12 > 0 else { return }

        let blow = EnemyDamage(amountQ12: Self.blow, attack: Self.weapon, heading: 0, impulse: .zero)
        world.encounter?.scene.direct(Twinfeeler.self) { $0.take(blow) }
        world.encounter?.scene.direct(Floatstinger.self) { $0.take(blow) }
        world.encounter?.scene.direct(MonsterCybil.self) { $0.take(blow) }
        world.encounter?.scene.direct(SplitHead.self) { $0.take(blow) }
        world.encounter?.scene.direct(MonsterIncubator.self) { $0.take(blow) }
        world.encounter?.scene.direct(Incubus.self) { $0.take(blow) }
    }
}
