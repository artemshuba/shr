import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring in the last room, not evidence of fidelity.

private func nowhere(_ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = World(
        map: try TestDisc.map(.nowhere, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: difficulty, opponents: .monsterIncubator))
    world.combatKey(.select(.rifle), down: true)
    return world
}

extension World {
    fileprivate var boss: MonsterIncubator? { combat?.enemies.first as? MonsterIncubator }

    fileprivate mutating func step(_ controls: Set<Control> = [], running: Bool = false) {
        advance(seconds: 1.0 / 120, controls: controls, running: running)
    }

    /// Takes all of its health from the boss, until the scene begins.
    fileprivate mutating func beat() {
        for _ in 0..<(120 * 60) where !inCutscene {
            encounter?.scene.direct(MonsterIncubator.self) { $0.hit(300 * 4096) }
            step()
        }
    }

    fileprivate func hears(_ cue: CombatCue) -> Bool { combat?.sounds.contains { $0.sample == .cue(cue) } == true }
}

/// The lightning gathers around the boss and strikes a Harry who stands still, who loses health.
@Test(.needsDisc) func monsterIncubatorStrikes() throws {
    var world = try nowhere()
    #expect(world.combatStatus?.enemies == 1 && world.combatStatus?.isOver == false && world.borderOpacity == 0)
    #expect(world.boss.map { simd_distance($0.position, [139.7, 0, 99.8]) < 0.01 } == true)

    var cues = Set<CombatCue>(), pieces = 0, sparks = 0, level = 0, health = 100
    for _ in 0..<(120 * 30) {
        world.step()
        cues.formUnion([.boltStrike, .boltHit].filter(world.hears))
        pieces = max(pieces, world.combat?.lightning?.pieces.count ?? 0)
        sparks = max(sparks, world.combat?.lightning?.sparks.count ?? 0)
        level = max(level, world.musicMix?.layers.max() ?? 0)
        health = min(health, world.combatStatus?.hp ?? 100)
    }
    #expect(cues == [.boltStrike, .boltHit], "\(cues)")
    #expect(pieces > 10 && sparks > 0 && level > 100 && health < 100, "\(pieces) \(sparks) \(level) \(health)")
    #expect(world.combat?.halo.count == 1 && world.combat?.night?.lamp != nil)
}

/// Harry cannot reach the boss. Its wave throws him back and costs him nothing by itself.
@Test(.needsDisc) func monsterIncubatorKeepsHarryAway() throws {
    var world = try nowhere(), nearest = Float.infinity, waves = 0, isPushed = false
    for _ in 0..<(120 * 20) {
        world.encounter?.scene.injury.recover(to: 100 * 4096, healing: 0)
        world.step([.forward], running: true)
        nearest = min(nearest, world.boss.map { simd_distance($0.position, world.player.position) } ?? 0)
        waves += world.combat?.lightning?.waves.count ?? 0
        isPushed = isPushed || world.hears(.repulse)
    }
    #expect(nearest > 1 && nearest < 4 && waves > 10 && isPushed, "\(nearest) \(waves)")
}

/// The button for the far view looks over Harry at the boss, func_800E14DC.
@Test(.needsDisc) func monsterIncubatorCamera() throws {
    var world = try nowhere()
    for _ in 0..<240 { world.step([.farView]) }
    let boss = try #require(world.boss?.position), eye = world.camera.position
    #expect(simd_distance(eye, boss) > simd_distance(world.player.position, boss) && abs(eye.y - 2.3) < 0.1)
}

/// func_800E7380: the boss sinks to the ground, speaks and burns away, and Harry stays alone in falling fire.
@Test(.needsDisc) func incubatorDies() throws {
    var world = try nowhere()
    world.encounter?.scene.injury.recover(to: 30 * 4096, healing: 0)
    world.beat()
    #expect(world.inCutscene && world.isStaged && world.combatStatus?.hp == 100 && world.combat?.lightning == nil)
    #expect(world.combat?.showsWeapon == false && world.events.flags.contains(582))

    var voices = [world.voiceCue].compactMap { $0 }, stops = 0, most = 0, flames = 0, roars = 0, ticks = 0
    var fades = [Float](), lines = [String]()
    while world.movieFrame == nil, ticks < 120 * 90 {
        // Nobody can skip it.
        world.skipCutscene()
        world.step([.forward])
        ticks += 1
        voices += [world.voiceCue].compactMap { $0 }
        stops += world.stopsVoice ? 1 : 0
        roars += world.hears(.groundFire) ? 1 : 0
        most = max(most, world.combat?.lightning?.sparks.count ?? 0)
        flames = max(flames, world.combat?.lightning?.flames.count ?? 0)
        if let line = world.subtitle, line != " ", lines.last != line { lines.append(line) }
        if let fade = world.combat?.figures.first??.fade { fades.append(fade) }
        #expect(world.borderOpacity > 0 && simd_distance(world.player.position, [139.7, 0, 104.1]) < 0.01)
    }
    // About half a minute, and the way of the disc to ten voices.
    #expect((120 * 34...120 * 44).contains(ticks), "\(ticks)")
    // Every page ends its voice, and most of those have ended before.
    #expect(voices == Array(0...9) && stops >= 9, "\(voices) \(stops)")
    #expect(lines.first == "Thank you daddy." && lines.contains("...Cheryl!!") && lines.count == 7, "\(lines)")
    #expect(fades == fades.sorted() && fades.first == 0 && fades.last ?? 0 == 1 && world.boss == nil)
    #expect(most > 50 && flames > 10 && roars > 0, "\(most) \(flames) \(roars)")
    #expect(world.blackOpacity == 1 && world.events.flags.isSuperset(of: [586, 587]))
    #expect(world.combat?.lightning == nil)
}

/// The two movies follow one another, and Harry stays in the empty room.
@Test(.needsDisc) func incubatorMovies() throws {
    var world = try nowhere()
    world.beat()
    while world.movieFrame == nil { world.step() }
    var other = world
    var last = [Int: Int](), ticks = 0
    while world.inCutscene, ticks < 120 * 120 {
        if let frame = world.movieFrame { last[world.movieNumber] = frame }
        #expect(world.blackOpacity == 1)
        world.step()
        ticks += 1
    }
    #expect(
        last == [LastMovie.farewell.rawValue: 157, LastMovie.ending.rawValue: 1420]
            && world.events.flags.isSuperset(of: [586, 587, 589, 590]), "\(last)")

    for _ in 0..<(120 * 3) { world.step() }
    #expect(world.blackOpacity == 0 && world.borderOpacity == 0 && !world.inCutscene && world.boss == nil)
    #expect(world.combat?.showsWeapon == true && world.combatStatus?.isOver == true)
    // The song has ended.
    #expect(world.musicMix?.layers.contains { $0 != 0 } != true)
    let place = world.player.position
    for _ in 0..<60 { world.step([.forward]) }
    #expect(simd_distance(world.player.position, place) > 0.3)

    // A press ends one movie, and leaving for the free camera ends everything.
    other.skipCutscene()
    #expect(other.movieFrame == nil && other.inCutscene)
    other.step()
    #expect(other.movieNumber == LastMovie.ending.rawValue && other.movieFrame == 0)
    var third = other
    other.skipCutscene()
    other.step()
    #expect(!other.inCutscene && other.boss == nil)
    third.finishForExploration()
    #expect(!third.inCutscene && third.boss == nil && third.events.flags.contains(589))
}

/// A new fight begins from nothing, in the middle of the scene too. Nothing happens after Harry's death.
@Test(.needsDisc) func incubatorFightRestarts() throws {
    var world = try nowhere()
    world.beat()
    for _ in 0..<(120 * 25) { world.step() }
    #expect(world.combat?.fires != nil)
    world.reset()
    #expect(!world.inCutscene && world.boss?.control.isBeaten == false && world.combat?.fires == nil)
    #expect(world.borderOpacity == 0 && !world.events.flags.contains(586))
    for _ in 0..<120 { world.step() }
    #expect(!world.inCutscene && world.combat?.halo.count == 1)

    world.encounter?.scene.injury.recover(to: 1, healing: 0)
    for _ in 0..<(120 * 60) where world.combat?.injury.dead == false { world.step() }
    #expect(world.combat?.injury.dead == true)
    for _ in 0..<(120 * 8) {
        world.encounter?.scene.direct(MonsterIncubator.self) { $0.hit(3000 * 4096) }
        world.step()
    }
    #expect(world.lastFight?.scene == nil && !world.events.flags.contains(586))
}
