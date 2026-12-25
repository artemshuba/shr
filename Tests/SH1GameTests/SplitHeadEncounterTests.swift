import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring in the boiler room, not evidence of fidelity.

private func arena(_ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = World(
        map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: difficulty, opponents: .splitHead))
    world.combatKey(.select(.shotgun), down: true)
    world.combatKey(.aim, down: true)
    return world
}

extension World {
    fileprivate var boss: SplitHead? { combat?.enemies.first as? SplitHead }

    fileprivate mutating func step(shooting: Bool = false) {
        if shooting {
            combatKey(.attack, down: true)
            combatKey(.attack, down: false)
        }
        advance(seconds: 1.0 / 120, controls: [], running: false)
    }

    /// Runs the fight until something has happened, for two minutes at most.
    fileprivate mutating func fight(shooting: Bool, until isDone: (World) -> Bool) {
        for tick in 0..<(120 * 120) {
            step(shooting: shooting && tick % 130 == 50)
            if isDone(self) { return }
        }
        Issue.record("The fight has not come that far.")
    }

    fileprivate func hears(_ cue: CombatCue) -> Bool { combat?.sounds.contains { $0.sample == .cue(cue) } == true }
}

/// The whole fight against a Harry who stands and shoots: a closed head, a roar that opens it, and a death that ends
/// the encounter. The music follows the head and stops with the boss.
@Test(.needsDisc) func splitHeadFight() throws {
    var world = try arena(.easy)
    let start = try #require(world.boss)
    #expect(simd_distance(start.position, [19.72, 0, 13.1]) < 0.01 && start.health == 25500)
    #expect(world.combatStatus?.enemies == 1 && world.combatStatus?.isOver == false)

    var closed = 0
    world.fight(shooting: true) { world in
        closed = max(closed, world.musicMix?.layers[1] ?? 0)
        return world.boss?.hasOpened == true
    }
    #expect(closed > 100 && world.musicMix?.layers[2] == 0)
    #expect(try #require(world.boss).health < 24000 && world.boss?.control.state == .roar)

    var hasRoared = false, hasDied = false, open = 0, strands = 0
    world.fight(shooting: true) { world in
        hasRoared = hasRoared || world.combat?.loops.contains { $0.cue == .splitRoar } == true
        open = max(open, world.musicMix?.layers[2] ?? 0)
        strands = max(strands, world.combat?.effects.strands.count ?? 0)
        hasDied = world.hears(.splitDeath)
        return world.boss?.health == 0
    }
    #expect(hasRoared && open > 0 && strands == 6)
    #expect(world.combatStatus?.isOver == true && world.combat?.injury.dead == false)

    // It falls with the update that kills it, or at the end of its stride.
    if !hasDied { world.fight(shooting: false) { $0.hears(.splitDeath) } }
    for _ in 0..<(120 * 25) { world.step() }
    #expect(world.musicMix?.layers.allSatisfy { $0 == 0 } == true)
    let boss = try #require(world.boss)
    #expect([.lie, .lieOpen].contains(boss.control.playback.motion) && boss.health == 0)
}

/// Harry opens the head and then waits. The jaws close on him, whatever health he has, and the boss goes on.
@Test(.needsDisc) func splitHeadBite() throws {
    let scream = 4731
    var world = try arena(.easy), screams = 0, snaps = 0
    // The arena has no story, but the voices of the disc.
    #expect(world.map.voice(scream) != nil)
    world.fight(shooting: true) { $0.boss?.hasOpened == true }
    world.fight(shooting: false) { world in
        if world.hears(.splitKill) { snaps += 1 }
        if world.voiceCommand == scream { screams += 1 }
        return world.combat?.injury.isSwallowed == true
    }
    #expect(world.boss?.control.hasHarry == true && world.combatStatus?.isOver == true)

    var chews = false
    for _ in 0..<(120 * 10) {
        world.step()
        if world.hears(.splitKill) { snaps += 1 }
        if world.voiceCommand == scream { screams += 1 }
        chews = chews || world.boss?.control.playback.motion == .swallow
    }
    #expect(screams == 1 && snaps == 1 && chews)
    #expect(try #require(world.combat).injury.hp == 0 && world.boss?.health ?? 0 > 0)
}

/// The body hits Harry on its way and pushes him along the floor. He never ends up inside of it.
@Test(.needsDisc) func splitHeadShove() throws {
    var world = try arena()
    let place = world.player.groundPosition
    world.fight(shooting: false) { ($0.combat?.injury.hp ?? 0) < 100 }
    world.fight(shooting: false) { $0.combat?.injury.reacting == false }
    #expect(simd_distance(world.player.groundPosition, place) > 0.1)
    // The walls of the arena, 3021...7066 by 3328...7373 in Q8.
    #expect((11.8...27.6).contains(world.player.position.x) && (11.2...27).contains(world.player.position.z))
}

/// Player_LogicUpdate turns a staggering Harry by Q12_ANGLE(5.6) a frame, his face or his back to the push. The values
/// follow player_control.c 2438–2475 by hand, for a push along 0.
@Test func shoveTurnsHarry() {
    var shove = PlayerShove()
    shove.press([0, 100])
    let backward = [(0, 0), (40, 0), (-63, 0), (64, 0), (65, 1), (500, 436), (-500, -436), (1024, 1024), (2048, 2048)]
    for (yaw, turned) in backward { #expect(shove.turned(yaw, forward: false) == turned, "\(yaw)") }
    let forward = [(0, 0), (1000, 1000), (1024, 1088), (-1500, -1564), (1900, 1964), (1984, 2048), (2047, 2048)]
    for (yaw, turned) in forward { #expect(shove.turned(yaw, forward: true) == turned, "\(yaw)") }
}

/// A swallowed Harry finishes the change of his gait first. Then nothing else can happen to him.
@Test func swallowWaitsForTheGait() {
    var injury = PlayerInjury(location: .boilerRoom)
    injury.swallow()
    let isEarly = injury.receiveBlow(changingGait: true)
    #expect(!isEarly && !injury.dead)

    let isTaken = injury.receiveBlow(changingGait: false)
    #expect(isTaken && injury.dead && injury.isSwallowed)

    let cries = injury.press([4000, 0], offset: [100, 0], yaw: 0, changingGait: false, isBossAlive: true)
    let isHitAgain = injury.receiveBlow(changingGait: false)
    #expect(cries.isEmpty && !isHitAgain)
}
