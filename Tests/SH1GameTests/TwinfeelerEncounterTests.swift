import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring in the hall under the mall, not evidence of fidelity.

private func hall(_ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = World(
        map: try TestDisc.map(.mall, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: difficulty, opponents: .twinfeeler))
    world.combatKey(.select(.shotgun), down: true)
    return world
}

extension World {
    fileprivate var boss: Twinfeeler? { combat?.enemies.first as? Twinfeeler }

    /// One update of a Harry who stands, turns to the larva while it is up and shoots at it.
    fileprivate mutating func step(shooting: Bool) {
        var controls = Set<Control>()
        if let boss, let harry = visiblePlayer {
            let way = boss.position - harry.position
            let error = remainder(atan2(way.x, -way.z) - harry.yaw, 2 * .pi)
            if abs(error) > 0.1 { controls = [error > 0 ? .right : .left] }
            combatKey(.aim, down: shooting && !boss.control.isUnderground && boss.isAlive)
            if shooting && !boss.control.isUnderground {
                combatKey(.attack, down: true)
                combatKey(.attack, down: false)
            }
        }
        advance(seconds: 1.0 / 120, controls: controls, running: false)
    }

    fileprivate func hears(_ cue: CombatCue) -> Bool { combat?.sounds.contains { $0.sample == .cue(cue) } == true }
}

/// The whole fight against a Harry who stands and shoots. The larva comes up, sinks again and dies in the end. The music
/// follows it above the floor and stops with it.
@Test(.needsDisc) func twinfeelerFight() throws {
    var world = try hall(.easy)
    let start = try #require(world.boss)
    #expect(simd_distance(start.position, world.player.position - [0, 10, 0]) < 0.01)
    #expect(world.combatStatus?.enemies == 1 && world.combatStatus?.isOver == false)

    var states = Set<TwinfeelerControl.State>(), cues = Set<CombatCue>(), level = 0, columns = 0, wounds = 0
    var isImmune = false
    for _ in 0..<(120 * 60) {
        world.step(shooting: true)
        let boss = try #require(world.boss), combat = try #require(world.combat)
        states.insert(boss.control.state)
        cues.formUnion([.feelerCry, .feelerRise, .feelerBurrow, .feelerAcid].filter(world.hears))
        level = max(level, world.musicMix?.layers[6] ?? 0)
        columns = max(columns, boss.ground.columns.count(where: \.isVisible))
        wounds = max(wounds, combat.effects.spray.count)
        if boss.control.state == .die { isImmune = combat.injury.isImmune }
        if boss.control.state == .gone { break }
    }
    #expect(states == [.lurk, .spit, .crawl, .dig, .die, .gone])
    #expect(cues == [.feelerCry, .feelerRise, .feelerBurrow, .feelerAcid])
    #expect(level > 100 && columns > 0 && wounds > 0 && isImmune)
    #expect(world.combatStatus?.isOver == true && world.combat?.injury.dead == false)

    // Only the holes are left of it.
    for _ in 0..<(120 * 8) { world.step(shooting: false) }
    #expect(world.musicMix?.layers.dropFirst(6).allSatisfy { $0 == 0 } == true)
    #expect(world.boss?.figure == nil && world.combat?.effects.acid.isEmpty == true)
}

/// A Harry who only turns to the larva is burnt first and rammed after that. In the end it kills him.
@Test(.needsDisc) func twinfeelerWins() throws {
    var world = try hall(), attacks = [Int](), health = 100
    for _ in 0..<(120 * 70) {
        world.step(shooting: false)
        let injury = try #require(world.combat).injury
        guard injury.hp < health else { continue }

        attacks.append(health - injury.hp)
        health = injury.hp
        if attacks.count == 1 { #expect(injury.headReaction && injury.animation?.key == 801) }
        if injury.dead { break }
    }
    // D_800AD580 leaves the damage of the acid at ten points.
    #expect(attacks.first == 10 && attacks.count > 5)
    #expect(world.combat?.injury.dead == true && world.combatStatus?.isOver == true)
}

/// MAP_POINTS of MAP4_S03, in the dark of the hall. Harry has his flashlight.
@Test(.needsDisc) func hallStart() throws {
    var world = try hall()
    #expect(simd_distance(world.player.position, [120, 0, -141.5]) < 0.001)
    #expect(abs(world.player.yaw + .pi / 4) < 0.001 && world.snowflakes.isEmpty && !world.openingAmbience)
    for _ in 0..<100 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    #expect(world.controlling && world.player.position.y == 0)
    // He stands on the grating in the middle. The rest of the floor is of another kind, with a step of its own.
    #expect(world.player.floorMaterial == 11)
    #expect(world.collision.bloodSurface([115 * 4096, 143 * 4096]).material == 5)
    #expect(PlayerFootsteps.sound(on: 5) == .hallStep)
    #expect(world.combat?.night?.environment == .on)
}

/// Harry runs against the walls from the middle. The one that breaks in the story is still whole.
@Test(.needsDisc) func hallWalls() throws {
    let world = try hall()
    for step in 0..<16 {
        let angle = Float(step) * .pi / 8, direction = SIMD2(cos(angle), sin(angle))
        var point = SIMD2<Float>(120, -141.5)
        for _ in 0..<600 { point = world.collision.move(point, direction * 0.05) }
        #expect((104...132).contains(point.x) && (-156...(-124)).contains(point.y), "\(step): \(point)")
        #expect(world.collision.ground(point) != nil)
    }
}

/// The shove of a blow counts for the reaction that it starts, and only once.
@Test func shoveCountsOnce() {
    let push = SIMD3(-1175, 183, -7081)
    var injury = PlayerInjury(location: .mall)
    injury.contact(10 * 4096, from: 0, attack: Twinfeeler.headButt.rawValue, push: push)
    let isFirst = injury.receive(heading: 0, changingGait: false), first = injury.takeJolt(isPoll: false),
        rest = injury.takeJolt(isPoll: false)
    #expect(isFirst && first.push == push && rest == .none)

    injury.contact(10 * 4096, from: 0, attack: Twinfeeler.headButt.rawValue, push: push)
    let isSecond = injury.receive(heading: 0, changingGait: false), second = injury.takeJolt(isPoll: true)
    #expect(!isSecond && second == .none && injury.hp == 80)
}

/// Acid costs ten points in place of whatever has hit him with it, and nothing while he reacts. A dying larva cannot
/// hurt him any more.
@Test func acidBurns() {
    var injury = PlayerInjury(location: .mall)
    injury.contact(30 * 4096, from: 0, attack: Twinfeeler.headButt.rawValue)
    injury.splash(.twinfeeler, from: 0)
    let isHurt = injury.receive(heading: 0, changingGait: false)
    #expect(isHurt && injury.hp == 90 && injury.headReaction)

    injury.splash(.twinfeeler, from: 0)
    let isHurtAgain = injury.receive(heading: 0, changingGait: false)
    #expect(!isHurtAgain && injury.hp == 90)

    var safe = PlayerInjury(location: .mall)
    safe.isImmune = true
    safe.splash(.twinfeeler, from: 0)
    let isSafeHurt = safe.receive(heading: 0, changingGait: false)
    #expect(!isSafeHurt && safe.hp == 100)
}

/// MAP4_S03 plays the reaction to a blow from the side at 10 keys a second and the others at 15.
@Test func hallReactions() {
    #expect(PlayerInjury.reaction(0, at: .mall).rate == 15 && PlayerInjury.reaction(2048, at: .mall).rate == 15)
    #expect(PlayerInjury.reaction(1024, at: .mall).rate == 10 && PlayerInjury.reaction(3072, at: .mall).rate == 10)
}
