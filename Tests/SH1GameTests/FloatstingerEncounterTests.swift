import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring on the roof over the mall, not evidence of fidelity.

private func roof(_ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = World(
        map: try TestDisc.map(.roof, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: difficulty, opponents: .floatstinger))
    world.combatKey(.select(.rifle), down: true)
    return world
}

extension World {
    fileprivate var boss: Floatstinger? { combat?.enemies.first as? Floatstinger }

    /// One update of a Harry who stands, turns to the moth and shoots at it.
    fileprivate mutating func step(shooting: Bool) {
        var controls = Set<Control>()
        if let boss, let harry = visiblePlayer, !inCutscene {
            let way = boss.position - harry.position
            let error = remainder(atan2(way.x, -way.z) - harry.yaw, 2 * .pi)
            if abs(error) > 0.1 { controls = [error > 0 ? .right : .left] }
            combatKey(.aim, down: shooting && boss.isAlive)
            if shooting {
                combatKey(.attack, down: true)
                combatKey(.attack, down: false)
            }
        }
        advance(seconds: 1.0 / 120, controls: controls, running: false)
    }

    fileprivate func hears(_ cue: CombatCue) -> Bool { combat?.sounds.contains { $0.sample == .cue(cue) } == true }
}

/// The whole fight against a Harry who stands and shoots, with the scene at its end. The music stops with the moth.
@Test(.needsDisc) func floatstingerFight() throws {
    var world = try roof(.easy)
    #expect(world.combatStatus?.enemies == 1 && world.combatStatus?.isOver == false)

    var cues = Set<CombatCue>(), level = 0, spray = 0, seconds = 0, omens = 0, whiteness = 0.0, staged = 0
    for tick in 0..<(120 * 150) {
        world.step(shooting: true)
        cues.formUnion([.mothCry, .mothHurt, .mothSting, .mothSpit, .mothDeath].filter(world.hears))
        level = max(level, world.musicMix?.layers.max() ?? 0)
        spray = max(spray, world.combat?.effects.spray.count ?? 0)
        omens += world.sceneSounds.count { $0.cue == .omen }
        if world.mothFall?.isStaged == true {
            staged += 1
            whiteness = max(whiteness, world.whiteOpacity)
        }
        seconds = tick / 120
        if world.boss == nil { break }
    }
    #expect(cues.isSuperset(of: [.mothHurt, .mothSpit, .mothDeath]), "\(cues)")
    #expect(level > 100 && spray > 0 && seconds < 149, "\(level) \(spray) \(seconds)")
    // It begins once while he stops, and three times more. 3.5 s with the moth and five until all is white.
    #expect(omens == 4 && whiteness == 1 && (120 * 8...120 * 9).contains(staged), "\(omens) \(whiteness) \(staged)")
    #expect(world.combatStatus?.isOver == true && world.combat?.injury.dead == false)

    // Harry has his controls back on the empty roof.
    #expect(!world.inCutscene && world.omenMix == nil && simd_distance(world.player.position, [-120, -2, -104]) < 0.01)
    for _ in 0..<(120 * 9) { world.step(shooting: false) }
    #expect(world.whiteOpacity == 0 && world.borderOpacity == 0 && world.mothFall == nil)
    #expect(world.musicMix?.layers.allSatisfy { $0 == 0 } == true)
}

/// The picture of the scene, func_800D6800: where the camera is, where the moth hangs and when it falls.
@Test(.needsDisc) func mothFallShowsTheMoth() throws {
    var world = try roof()
    world.encounter?.scene.direct(Floatstinger.self) { $0.hit(9999 * 4096) }
    // It takes only so much damage at a time.
    while world.mothFall?.isStaged != true {
        world.encounter?.scene.direct(Floatstinger.self) { $0.hit(300 * 4096) }
        world.step(shooting: false)
    }
    world.step(shooting: false)
    #expect(simd_distance(world.camera.position, [-118.22, -1.46, -105.67]) < 0.01)
    #expect(world.borderOpacity == 1 && world.inCutscene && world.combat?.effects.sprites.isEmpty == true)
    for _ in 0..<(120 * 3) { world.step(shooting: false) }
    let boss = try #require(world.boss)
    #expect(simd_distance(boss.position, [-120, -2, -108]) < 0.05 && boss.control.flight.yaw == 2048)
    #expect(boss.control.playback.motion == .hover && world.whiteOpacity == 0)

    world.skipCutscene()
    for _ in 0..<(120 * 2) { world.step(shooting: false) }
    #expect(world.boss?.control.playback.motion == .fall && world.whiteOpacity > 0.1)

    // The host can leave, as for the free camera.
    world.controlHarry(false)
    world.controlHarry(true)
    #expect(world.boss == nil && world.whiteOpacity == 0 && !world.inCutscene)
}

/// A Harry who only turns to the moth loses.
@Test(.needsDisc) func floatstingerWins() throws {
    var world = try roof(.hard), attacks = [Int](), health = 100
    for _ in 0..<(120 * 100) {
        world.step(shooting: false)
        let injury = try #require(world.combat).injury
        guard injury.hp < health else { continue }

        attacks.append(health - injury.hp)
        health = injury.hp
        if injury.dead { break }
    }
    #expect(world.combat?.injury.dead == true && attacks.count > 3, "\(attacks)")
}

/// MAP_POINTS of MAP4_S05, in the dark under the moth. Harry has his flashlight, and a little light is everywhere.
@Test(.needsDisc) func roofStart() throws {
    var world = try roof()
    #expect(simd_distance(world.player.position, [-120, -2, -109]) < 0.001)
    #expect(abs(world.player.yaw - .pi / 2) < 0.001 && world.snowflakes.isEmpty && !world.openingAmbience)
    for _ in 0..<100 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    #expect(world.controlling && world.player.position.y == -2)
    #expect(world.combat?.night?.environment == .brightOn)
    let boss = try #require(world.boss)
    #expect(simd_distance(boss.position, world.player.position) < 8)
}
