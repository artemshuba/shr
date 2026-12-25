import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring in the street, not evidence of fidelity.

private func practice(_ opponents: CombatOpponents) throws -> World {
    var world = World(
        map: try TestDisc.map(.opening, loadStory: false), combatAssets: try TestDisc.combatAssets())
    world.reset(combatRules: CombatRules(difficulty: .normal, opponents: opponents))
    return world
}

private extension World {
    var worms: [Bloodsucker] { (combat?.enemies ?? []).compactMap { $0 as? Bloodsucker } }
    var loops: [CombatCue: CombatMix] {
        Dictionary(uniqueKeysWithValues: (combat?.loops ?? []).map { ($0.cue, $0.mix) })
    }
    /// How far Harry is from the worms, metres.
    var distance: Float? {
        guard let harry = visiblePlayer?.groundPosition, let worm = worms.first else { return nil }
        return simd_distance(harry, SIMD2(worm.position.x, worm.position.z))
    }
}

/// Harry stands out of reach, 3 m away. They sway, and both sounds rise from silence.
@Test(.needsDisc)
func combatBloodsuckerRest() throws {
    var world = try practice(.bloodsuckers)
    #expect(world.worms.map(\.healthQ12) == [1, 0, 0] && world.combat?.status.enemies == 3)
    let distance = try #require(world.distance)
    #expect(Set(world.worms.map(\.position)).count == 1 && abs(distance - 3) < 0.01)

    world.advance(seconds: 1.0 / 120, controls: [], running: false)
    let start = world.loops
    #expect(start.count == 2 && start[.wormHum]?.left == 0)
    for _ in 0..<(120 * 3) { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    #expect(world.worms.allSatisfy { $0.control.state == .calm && $0.control.isAt(.sway) })
    let hum = try #require(world.loops[.wormHum]), gurgle = try #require(world.loops[.wormGurgle])
    // The reference run leaves attenuations of 224 and 151 at 3 m. Entries 1525 and 1527 take 20 off a volume of 127.
    #expect([hum.volume, gurgle.volume] == [255 - 224, 255 - 151])
    #expect([hum, gurgle].map { max($0.left, $0.right) } == [107 - 107 * 224 / 255, 107 - 107 * 151 / 255])
    #expect(try #require(world.combat).injury.health == 409600)
}

/// A menu stops both sounds. Afterwards they come back as loud as they were.
@Test(.needsDisc)
func menuSilencesBloodsuckers() throws {
    var world = try practice(.bloodsuckers)
    for _ in 0..<(120 * 3) { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    var scene = try #require(world.combat)
    #expect(scene.loops.count == 2)
    scene.hide()
    let worm = try #require(scene.enemies.compactMap { $0 as? Bloodsucker }.first)
    #expect(scene.isHidden && scene.loops.isEmpty && !worm.voice.gurgles && worm.voice.gurgle == 4096)
}

/// Harry walks up to them. They lash about, the second sound dies away, and a bite throws him back until he is out of
/// reach. The same bites go on while he reacts and cost nothing.
@Test(.needsDisc)
func combatBloodsuckerBite() throws {
    var world = try practice(.bloodsuckers)
    var bitten = false, ticks = 0
    while try #require(world.combat).injury.health == 409600 && ticks < 120 * 20 {
        world.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
        bitten = bitten || world.combat?.sounds.contains { $0.sample == .cue(.bite) } == true
        ticks += 1
    }
    let scene = try #require(world.combat), hurt = scene.injury.health
    #expect(bitten && hurt < 409600 && world.worms.allSatisfy { $0.control.state == .roused })
    guard case .push = scene.injury.momentum else {
        Issue.record("No push")
        return
    }

    let touched = try #require(world.distance)
    while try #require(world.combat).injury.reacting {
        world.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
        #expect(world.combat?.injury.health == hurt)
    }
    #expect(world.loops[.wormGurgle] == nil && world.loops[.wormHum] != nil)
    let thrown = try #require(world.distance)
    #expect(thrown - touched > 0.25)
}

private func frame(_ player: TownPlayer, on street: TownCollision, poll: Bool) -> EnemyFrame {
    EnemyFrame(
        step: CombatStep(delta: 34, control: poll ? 164 : 0), player: player, collision: street, difficulty: .normal,
        armed: false, aiming: false, aimTime: 0, target: nil, finisher: nil, noise: 0, light: .day)
}

/// One bite per frame of the original, whatever the rate of the simulation. Harry stands at a mouth.
@Test(.needsDisc)
func combatBloodsuckerPoll() throws {
    let assets = try BloodsuckerAssets(TestDisc.library()), street = try combatStreet()
    let worms = (0..<3).map { Bloodsucker($0, spawn: .fed, at: .zero, yaw: 0, assets: assets) }
    var group = CombatEnemyGroup(worms), harry = PlayerInjury()
    var field = CombatField(random: CombatRandom(seed: 1514)), player = TownPlayer(collision: street)
    let mouth = worms[0].body.center
    player.place(at: [mouth.x, mouth.z], facing: 0, collision: street)

    var hits = [Int]()
    for tick in 0..<24 {
        let poll = tick.isMultiple(of: 5)
        let before = harry.pending
        group.advance(
            frame(player, on: street, poll: poll),
            harry: &harry, field: &field)
        if harry.pending > before { hits.append(tick) }
    }
    #expect(hits == [0, 5, 10, 15, 20])
}

/// Combat_MeleeHitCheck looks for a wall between the root of the worm, at the height of its volume, and Harry. A wall
/// that reaches this line stops the bite. A lower one lets it through.
@Test(.needsDisc)
func combatBloodsuckerWall() throws {
    let assets = try BloodsuckerAssets(TestDisc.library())
    let worm = Bloodsucker(0, spawn: .fed, at: .zero, yaw: 0, assets: assets), mouth = worm.body.center
    let harry = BodyVolume.harry([mouth.x, 0, mouth.z])
    #expect(try worm.bite(harry, collision: combatStreet()) != nil)
    // From 0.17 m the ray climbs to the top of Harry's volume. Where the wall stands it is 0.29 m high.
    for (height, stops): (Float, Bool) in [(0.35, true), (0.25, false)] {
        let wall = StreetBarrier(start: [-3, -0.1], end: [3, -0.1], radius: 0.02, height: height)
        #expect(try (worm.bite(harry, collision: combatStreet(walls: [wall])) == nil) == stops, "\(height)")
    }
}

/// The blood pack makes them drink once and then go on. They do not mind Harry any more, but a touch still hurts.
@Test(.needsDisc)
func combatBloodsuckerFed() throws {
    for preset in [CombatOpponents.bloodPack, .fedBloodsuckers] {
        var world = try practice(preset), swallowed = false
        for _ in 0..<(120 * 20) where world.combat?.injury.health == 409600 {
            world.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
            swallowed = swallowed || world.worms.contains { $0.control.isAt(.swallow) }
            #expect(!world.worms.contains { $0.control.isAt(.thrash) || $0.control.isAt(.sway) })
        }
        #expect(swallowed == (preset == .bloodPack), "\(preset)")
    }
}

/// Weapons hit them and draw the smallest amount of blood. None of them dies or takes notice.
@Test(.needsDisc)
func combatBloodsuckerInvulnerable() throws {
    var world = try practice(.bloodsuckers), stained = false, sounds: Set<Int> = []
    world.combatKey(.select(.shotgun), down: true)
    world.combatKey(.aim, down: true)
    for tick in 0..<(120 * 12) {
        world.combatKey(.attack, down: tick > 48 && (tick / 24).isMultiple(of: 2))
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let scene = try #require(world.combat)
        stained = stained || scene.effects.sprites.contains { !$0.smoke }
        sounds.formUnion(scene.sounds.map(\.sample.id))
    }
    #expect(stained && world.combat?.hasTarget == true && world.combat?.status.enemies == 3)
    #expect(world.worms.map(\.healthQ12) == [1, 0, 0] && world.worms.allSatisfy { $0.control.state == .calm })
}

/// Another fight has none of their sounds.
@Test(.needsDisc)
func combatBloodsuckerSilence() throws {
    var world = try practice(.bloodsuckers)
    for _ in 0..<120 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    #expect(world.loops.count == 2)
    world.reset(combatRules: CombatRules(difficulty: .normal, opponents: .groaners))
    world.advance(seconds: 1.0 / 120, controls: [], running: false)
    #expect(world.loops.isEmpty)
}

/// Bloodsucker_Update plays both sounds for the worm of step 18 alone.
@Test(.needsDisc)
func combatBloodsuckerFirstVoice() throws {
    let assets = try BloodsuckerAssets(TestDisc.library()), street = try combatStreet()
    for worm in 0..<3 {
        var group = CombatEnemyGroup([Bloodsucker(worm, spawn: .hungry, at: .zero, yaw: 0, assets: assets)])
        var harry = PlayerInjury(), field = CombatField(random: CombatRandom(seed: 1514))
        group.advance(frame(TownPlayer(collision: street), on: street, poll: true), harry: &harry, field: &field)
        #expect(field.loops.map(\.cue) == (worm == 0 ? [.wormHum, .wormGurgle] : []))
    }
}

/// timer_F4 falls to zero first and ends the sound one update later, below zero.
@Test func combatBloodsuckerVoiceEnd() {
    var voice = BloodsuckerVoice()
    #expect(voice.gurgle(false, delta: 1024) == nil)
    #expect(
        voice.gurgle(true, delta: 1024) == .play(volume: 64) && voice.gurgle(true, delta: 1024) == .play(volume: 128))
    #expect(voice.gurgle(false, delta: 1024) == .keep && voice.gurgle(false, delta: 1024) == .keep)
    #expect(voice.gurgles && voice.gurgle(false, delta: 1024) == .stop && !voice.gurgles && voice.gurgle == 0)
}
