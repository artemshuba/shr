import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring on the merry-go-round, not evidence of fidelity.

private func carousel(_ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = World(
        map: try TestDisc.map(.carousel, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: difficulty, opponents: .monsterCybil))
    world.combatKey(.select(.rifle), down: true)
    return world
}

extension World {
    fileprivate var boss: MonsterCybil? { combat?.enemies.first as? MonsterCybil }

    fileprivate mutating func step(_ controls: Set<Control> = [], running: Bool = false) {
        advance(seconds: 1.0 / 120, controls: controls, running: running)
    }

    /// Takes the health of one phase from Cybil.
    fileprivate mutating func beat() {
        for _ in 0..<(120 * 30) where carousel?.isInScene != true {
            encounter?.scene.direct(MonsterCybil.self) { $0.hit(300 * 4096) }
            step()
        }
    }

    fileprivate func hears(_ cue: CombatCue) -> Bool { combat?.sounds.contains { $0.sample == .cue(cue) } == true }
}

/// She rides away from a Harry who runs in circles, shoots at him when he stops, and the merry-go-round turns under her.
@Test(.needsDisc) func monsterCybilRidesAndShoots() throws {
    var world = try carousel()
    #expect(world.combatStatus?.enemies == 1 && world.combatStatus?.isOver == false)
    #expect(simd_distance(world.player.position, [25, 0, -100]) < 0.1 && abs(world.player.yaw + .pi / 8) < 0.001)

    var cues = Set<CombatCue>(), turned = Set<SIMD4<Float>>(), level = 0, rides = 0, humming = 0
    for tick in 0..<(120 * 90) {
        if world.combat?.injury.health ?? 0 < 30 * 4096 {
            world.encounter?.scene.injury.recover(to: 100 * 4096, healing: 0)
        }
        world.step(tick > 120 * 60 ? [] : tick % 360 < 180 ? [.forward, .left] : [.forward], running: true)
        cues.formUnion([.cybilRide, .cybilShot].filter(world.hears))
        turned.formUnion(world.movingParts.first { $0.kind == .carouselWall }.map { [$0.rotation.vector] } ?? [])
        level = max(level, world.musicMix?.layers.max() ?? 0)
        rides += world.events.flags.contains(455) ? 1 : 0
        humming += world.combat?.loops.contains { $0.cue == .carousel } == true ? 1 : 0
        // The camera of the original is always on its circle.
        let eye = world.camera.position
        #expect(abs(simd_distance(SIMD2(eye.x, eye.z), [20, -100]) - 5.5) < 0.2 && abs(eye.y - 2.4) < 0.001)
    }
    #expect(cues == [.cybilRide, .cybilShot], "\(cues)")
    #expect(turned.count > 100 && rides > 100 && humming > 100 && level > 100, "\(turned.count) \(rides) \(level)")
}

/// Six horses in the outer ring and four in the inner one, the wall with its stripes, the fence with one gate and four columns.
@Test(.needsDisc) func carouselParts() throws {
    let world = try carousel()
    let parts = Dictionary(grouping: world.movingParts, by: \.kind)
    #expect(
        parts.mapValues(\.count) == [
            .outerHorse: 6, .innerHorse: 4, .carouselWall: 1, .carouselStripes: 1, .carouselGate: 1, .carouselFence: 7,
            .carouselColumn: 4,
        ])
    #expect(parts[.carouselWall]?.first?.position == [20, -1, -100])
    #expect(abs((parts[.carouselGate]?.first?.position.y ?? 0) - 0.3) < 0.001)
    #expect(parts[.outerHorse, default: []].allSatisfy { simd_distance($0.position, [20, $0.position.y, -100]) > 3 })
    // No other place moves them.
    #expect(World(map: try TestDisc.map(.roof, loadStory: false)).movingParts.isEmpty)
}

/// func_800E2950: Cybil throws the pistol away, Harry stands where the scene puts him, and the fight goes on.
@Test(.needsDisc) func cybilThrowsThePistol() throws {
    var world = try carousel()
    world.beat()
    #expect(world.inCutscene && world.borderOpacity == 1 && world.blackOpacity == 0)
    #expect(simd_distance(world.player.position, [23, 0, -103]) < 0.05)
    #expect(simd_distance(world.camera.position, [18, 1.5, -94.5]) < 0.001)
    #expect(world.combat?.night?.lamp?.position == [18, 1.5, -94.5])

    // Nobody can skip it.
    world.skipCutscene()
    var ticks = 0, cues = Set<CombatCue>()
    while world.inCutscene, ticks < 120 * 20 {
        world.step([.forward])
        cues.formUnion([.pistolCock, .pistolDrop].filter(world.hears))
        ticks += 1
    }
    #expect((120 * 2...120 * 12).contains(ticks) && cues.contains(.pistolDrop), "\(ticks) \(cues)")
    #expect(world.events.flags.isSuperset(of: [444, 445]) && !world.events.flags.contains(446))
    #expect(world.boss?.isAlive == true && world.combat?.night?.lamp == nil)

    // The bars go away while Harry has his controls again.
    #expect(world.borderOpacity > 0.9)
    for _ in 0..<(120 * 3) { world.step() }
    #expect(world.borderOpacity == 0 && world.combat?.injury.dead == false)
}

/// The movie of her end leads to the scene in which Harry holds her, and that to the empty merry-go-round.
@Test(.needsDisc) func cybilEnds() throws {
    var world = try carousel()
    world.beat()
    while world.inCutscene { world.step() }
    world.beat()
    #expect(world.events.flags.contains(446) && world.movieFrame == nil)

    // A third of a second to black, then the whole movie.
    var fade = 0
    while world.movieFrame == nil, fade < 120 {
        world.step()
        fade += 1
    }
    #expect((38...44).contains(fade) && world.blackOpacity == 1, "\(fade)")
    let frames = try #require(world.map.media?.frames.count)
    var last = 0
    while let frame = world.movieFrame {
        last = frame
        world.step()
    }
    #expect(last == frames - 1 && world.inCutscene)

    var ticks = 0, isShown = false
    while world.inCutscene, ticks < 120 * 20 {
        world.step()
        ticks += 1
        guard world.blackOpacity == 0 else { continue }

        isShown = true
        #expect(world.isStaged && world.borderOpacity > 0 && world.combat?.showsWeapon == false)
        let harry = try #require(world.visiblePlayer?.position), boss = try #require(world.boss?.position)
        #expect(simd_distance(harry, boss) < 2, "\(harry) \(boss)")
    }
    // The last picture stays for 7 s, and turns black in 2 s.
    #expect(isShown && (120 * 9 - 6...120 * 9 + 12).contains(ticks), "\(ticks)")
    #expect(world.events.flags.isSuperset(of: [447, 450, 463, 470]) && world.combatStatus?.isOver == true)

    for _ in 0..<(120 * 2) { world.step() }
    #expect(world.blackOpacity == 0 && world.borderOpacity == 0 && !world.inCutscene && world.boss == nil)
    #expect(world.combat?.showsWeapon == true && world.combat?.night?.lamp == nil)
    #expect(world.musicMix?.layers.allSatisfy { $0 == 0 } == true)
}

/// A press ends the movie, and then the last picture. Leaving for the free camera ends everything at once.
@Test(.needsDisc) func cybilsEndCanBeSkipped() throws {
    var world = try carousel()
    world.beat()
    while world.inCutscene { world.step() }
    world.beat()
    while world.movieFrame == nil { world.step() }
    var other = world
    world.skipCutscene()
    #expect(world.movieFrame == nil && world.inCutscene)
    for _ in 0..<120 { world.step() }
    #expect(world.blackOpacity == 0 && world.isStaged)
    world.skipCutscene()
    var ticks = 0
    while world.inCutscene, ticks < 120 * 5 {
        world.step()
        ticks += 1
    }
    #expect((235...250).contains(ticks), "\(ticks)")

    other.finishForExploration()
    #expect(!other.inCutscene && other.boss == nil && other.events.flags.contains(447))
}

/// A new fight begins from nothing, in the middle of a scene too.
@Test(.needsDisc) func carouselRestarts() throws {
    var world = try carousel()
    world.beat()
    world.reset()
    #expect(!world.inCutscene && world.boss?.control.isDone == false && !world.events.flags.contains(444))
    #expect(world.borderOpacity == 0 && simd_distance(world.player.position, [25, 0, -100]) < 0.1)
    for _ in 0..<120 { world.step() }
    #expect(!world.inCutscene)
}
