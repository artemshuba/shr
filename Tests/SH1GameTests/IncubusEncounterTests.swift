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
        rules: CombatRules(difficulty: difficulty, opponents: .incubus))
    world.combatKey(.select(.rifle), down: true)
    return world
}

extension World {
    fileprivate var boss: Incubus? { combat?.enemies.first as? Incubus }

    fileprivate mutating func step(_ controls: Set<Control> = [], running: Bool = false) {
        advance(seconds: 1.0 / 120, controls: controls, running: running)
    }

    /// Takes all of its health from the boss, until the scene begins.
    fileprivate mutating func beat() {
        for _ in 0..<(120 * 60) where !inCutscene {
            encounter?.scene.direct(Incubus.self) { $0.hit(600 * 4096) }
            step()
        }
    }

    /// Goes on until a movie starts, or two minutes have passed.
    ///
    /// - Returns: How many ticks it took.
    fileprivate mutating func reachMovie(_ watch: (World) -> Void = { _ in }) -> Int {
        var ticks = 0
        while movieFrame == nil, ticks < 120 * 120 {
            step([.forward])
            ticks += 1
            watch(self)
        }
        return ticks
    }

    /// The number of the song that is on.
    fileprivate var song: Int? {
        guard let mix = musicMix, map.songs.indices.contains(mix.song) else { return nil }

        return map.songs[mix.song].number
    }

    fileprivate func hears(_ cue: CombatCue) -> Bool { combat?.sounds.contains { $0.sample == .cue(cue) } == true }

    fileprivate func hums(_ cue: CombatCue) -> Bool { combat?.loops.contains { $0.cue == cue } == true }

    fileprivate func has(_ part: MapProp.Kind) -> Bool { movingParts.contains { $0.kind == part } }
}

/// It hovers over the middle and throws its lightning at a Harry who stands still, who loses health.
@Test(.needsDisc) func incubusStrikes() throws {
    var world = try nowhere()
    #expect(world.combatStatus?.enemies == 1 && world.combatStatus?.isOver == false && world.borderOpacity == 0)

    var cues = Set<CombatCue>(), pieces = 0, health = 100
    // While it is on its guard all four layers play, and otherwise only the first.
    var loudest = [0, 0, 0, 0, 0]
    for _ in 0..<(120 * 30) {
        world.step()
        cues.formUnion([.wingBeat, .thunderClap, .thunderRoll, .boltStrike, .boltHit].filter(world.hears))
        pieces = max(pieces, world.combat?.lightning?.pieces.count ?? 0)
        if world.song == 40, let layers = world.musicMix?.layers.prefix(loudest.count) {
            loudest = zip(loudest, layers).map(max)
        }
        health = min(health, world.combatStatus?.hp ?? 100)
    }
    #expect(cues.isSuperset(of: [.wingBeat, .boltHit]), "\(cues)")
    #expect(pieces > 10 && health < 100 && loudest.dropFirst().allSatisfy { $0 > 60 }, "\(pieces) \(health) \(loudest)")
    // The light around the boss belongs to its last scene.
    #expect(world.combat?.halo.isEmpty == true && world.combat?.night?.lamp != nil)
}

/// func_800E62CC: it burns up in its own lightning, and the woman whom it leaves behind gives Harry the baby.
@Test(.needsDisc) func incubusDies() throws {
    var world = try nowhere()
    world.encounter?.scene.injury.recover(to: 30 * 4096, healing: 0)
    world.beat()
    #expect(world.inCutscene && world.isStaged && world.events.flags.contains(578))
    #expect(world.combat?.showsWeapon == false)

    var voices = [world.voiceCue].compactMap { $0 }, figures = 0, embers = 0, stars = 0, halo = 0
    var fades = [Float](), hasGlown = false, hasHeldBaby = false, showsBaby = false, hums = Set<CombatCue>()
    let ticks = world.reachMovie { world in
        voices += [world.voiceCue].compactMap { $0 }
        figures = max(figures, world.lastFight?.scene?.stage.figures.count ?? 0)
        embers = max(embers, world.encounter?.scene.fires?.embers?.livingCount ?? 0)
        stars = max(stars, world.encounter?.scene.fires?.stars.count ?? 0)
        halo = max(halo, world.combat?.halo.count ?? 0)
        if let boss = world.combat?.figures.first ?? nil, boss.look == .glows {
            hasGlown = true
            fades.append(boss.fade)
        }
        hasHeldBaby = hasHeldBaby || world.lastFight?.scene?.stage.holdsBaby == true
        showsBaby = showsBaby || world.has(.baby)
        hums.formUnion([.tremor, .tremorEcho, .lastTremor, .lastTremorEcho].filter(world.hums))
    }
    // 1122 pictures at 10 a second, without the 123 of Cybil.
    #expect((120 * 95...120 * 110).contains(ticks), "\(ticks)")
    #expect(voices == [IncubusFinale.death] && figures == 2 && halo == 2, "\(voices) \(figures) \(halo)")
    #expect(hasGlown && fades == fades.sorted() && fades.first == 0 && (0.75...0.85).contains(fades.last ?? 0))
    #expect(embers > 20 && stars == 2 && showsBaby && hasHeldBaby, "\(embers) \(stars)")
    #expect(hums == [.tremor, .tremorEcho, .lastTremor, .lastTremorEcho], "\(hums)")
    #expect(world.boss == nil && world.movieNumber == LastMovie.ruin.rawValue && world.blackOpacity == 1)
    #expect(world.events.flags.isSuperset(of: [579, 592, 593]))
}

/// func_800E86BC: Harry runs through the falling fire with the baby and comes out into the snow.
@Test(.needsDisc) func incubusEscape() throws {
    var world = try nowhere()
    world.beat()
    _ = world.reachMovie()
    world.skipCutscene()
    world.step()
    #expect(world.movieFrame == nil && world.inCutscene && world.events.flags.contains(580))

    var voices = [Int](), fires = 0, flakes = 0, whitest = 0.0, lights = [LightPreset](), hasLeftHer = false
    var isHidden = false, places = Set<MapProp.Kind>(), hasSong = false
    let ticks = world.reachMovie { world in
        voices += [world.voiceCue].compactMap { $0 }
        fires = max(fires, world.encounter?.scene.fires?.living.count ?? 0)
        flakes = max(flakes, world.snowflakes.count)
        whitest = max(whitest, world.whiteOpacity)
        hasLeftHer = hasLeftHer || world.lastFight?.scene?.stage.figures.isEmpty == false
        isHidden = isHidden || world.hidesHarry
        hasSong = hasSong || world.song == 35 && world.musicMix?.layers[5] ?? 0 > 60
        places.formUnion(world.movingParts.map(\.kind))
        if let light = world.combat?.night?.preset, lights.last != light { lights.append(light) }
    }
    #expect((120 * 24...120 * 34).contains(ticks), "\(ticks)")
    #expect(voices == [IncubusFinale.song] && fires > 40, "\(voices) \(fires)")
    // particle.c has 300 flakes for heavy snow.
    #expect((280...300).contains(flakes), "\(flakes)")
    #expect(
        whitest == 1 && hasSong && hasLeftHer && isHidden && places == [.otherWay, .otherDepths, .realWay], "\(places)")
    #expect(world.movieNumber == LastMovie.escape.rawValue && world.events.flags.isSuperset(of: [575, 585, 587]))
    #expect(world.combatStatus?.hp == 100)
}

/// The last movie follows the one of the escape, and Harry stays in the empty room.
@Test(.needsDisc) func incubusMovies() throws {
    var world = try nowhere()
    world.beat()
    var other = world
    var shown = [Int]()
    for _ in 0..<3 {
        _ = world.reachMovie()
        shown.append(world.movieNumber)
        world.skipCutscene()
        world.step()
    }
    #expect(shown == [LastMovie.ruin, .escape, .ending].map(\.rawValue))
    #expect(
        !world.inCutscene && world.boss == nil && world.events.flags.isSuperset(of: [579, 580, 585, 587, 589, 590]))

    for _ in 0..<(120 * 3) { world.step() }
    #expect(world.blackOpacity == 0 && world.whiteOpacity == 0 && world.borderOpacity == 0 && world.snowflakes.isEmpty)
    #expect(world.combat?.showsWeapon == true && world.combatStatus?.isOver == true)
    #expect(world.musicMix?.layers.contains { $0 != 0 } != true)
    let place = world.player.position
    for _ in 0..<60 { world.step([.forward]) }
    #expect(simd_distance(world.player.position, place) > 0.3)

    // Leaving for the free camera ends everything.
    other.finishForExploration()
    #expect(!other.inCutscene && other.boss == nil && other.events.flags.contains(589))
}

/// A new fight begins from nothing, in the middle of the scene too. Nothing happens after Harry's death.
@Test(.needsDisc) func incubusFightRestarts() throws {
    var world = try nowhere()
    world.beat()
    for _ in 0..<(120 * 45) { world.step() }
    #expect(world.combat?.fires != nil && world.combat?.halo.isEmpty == false)
    world.reset()
    #expect(!world.inCutscene && world.boss?.control.isBeaten == false && world.combat?.fires == nil)
    #expect(world.borderOpacity == 0 && !world.events.flags.contains(579) && world.combat?.halo.isEmpty == true)

    world.encounter?.scene.injury.recover(to: 1, healing: 0)
    for _ in 0..<(120 * 90) where world.combat?.injury.dead == false { world.step() }
    #expect(world.combat?.injury.dead == true)
    for _ in 0..<(120 * 8) {
        world.encounter?.scene.direct(Incubus.self) { $0.hit(3000 * 4096) }
        world.step()
    }
    #expect(world.lastFight?.scene == nil && !world.events.flags.contains(579))
}
