import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// Regressions of the wiring in the street, not evidence of fidelity.

private func practice() throws -> World {
    let disc = try TestDisc.library()
    var world = World(map: try disc.map(.opening, loadStory: false), combatAssets: try CombatAssets(disc))
    world.reset(combatRules: CombatRules(difficulty: .normal, opponents: .larvalStalkers))
    return world
}

private extension World {
    var larvae: [LarvalStalker] { (combat?.enemies ?? []).compactMap { $0 as? LarvalStalker } }
}

/// Harry stands still in the open. They come up to him again and again, and never harm him.
@Test(.needsDisc)
func combatLarvalStalkerVisit() throws {
    var world = try practice()
    #expect(world.larvae.count == 2)

    let health = try #require(world.combat).injury.health
    var closest = Float.infinity, states: Set<LarvalStalkerControl.State> = []
    for _ in 0..<(120 * 40) {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let harry = try #require(world.visiblePlayer).groundPosition
        for larva in world.larvae {
            states.insert(larva.control.state)
            closest = min(closest, simd_distance(larva.point, harry))
        }
    }
    #expect(states.isSuperset(of: [.watch, .approach]) && !states.contains(.flee) && closest < 1)
    #expect(try #require(world.combat).injury.health == health && world.combat?.injury.pin == nil)
}

/// Shots, swings and Harry himself pass through it, and aim never locks on it.
@Test(.needsDisc, arguments: [Weapon.shotgun, .pipe])
func combatLarvalStalkerUntouched(weapon: Weapon) throws {
    var world = try practice()
    world.combatKey(.select(weapon), down: true)
    world.combatKey(.aim, down: true)

    for tick in 0..<(120 * 12) {
        world.combatKey(.attack, down: tick > 48 && (tick / 24).isMultiple(of: 2))
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let scene = try #require(world.combat)
        #expect(!scene.hasTarget && scene.effects.sprites.allSatisfy(\.smoke) && scene.effects.stains.isEmpty)
    }
    #expect(world.larvae.allSatisfy { $0.healthQ12 == 300 * 4096 })
}

/// Harry runs after them. Each cries out, falls now and then, tires and is gone, and the fight is over.
@Test(.needsDisc)
func combatLarvalStalkerChase() throws {
    var world = try practice()
    var states: Set<LarvalStalkerControl.State> = [], cries = 0, faded: Float = 0
    for _ in 0..<(120 * 180) where world.larvae.contains(where: { $0.healthQ12 >= 0 }) {
        world.advance(seconds: 1.0 / 120, controls: pursuit(in: world), running: true)
        world.larvae.forEach { states.insert($0.control.state) }
        cries += (world.combat?.sounds ?? []).count { $0.sample == .cue(.larvalFright) }
        faded = max(faded, world.combat?.figures.compactMap { $0?.fade }.max() ?? 0)
    }
    #expect(states.isSuperset(of: [.watch, .flee, .vanished]) && cries >= 2 && faded == 1)
    #expect(world.larvae.allSatisfy { $0.healthQ12 < 0 } && world.combat?.figures.allSatisfy { $0 == nil } == true)
}

/// Keys that turn Harry to the nearest one left and run.
private func pursuit(in world: World) -> Set<Control> {
    guard let player = world.visiblePlayer else { return [] }

    let harry = player.groundPosition
    let prey = world.larvae.filter { $0.healthQ12 >= 0 }.min {
        simd_distance($0.point, harry) < simd_distance($1.point, harry)
    }
    guard let prey else { return [] }

    let turn = ((prey.point - harry).yaw - player.yaw).wrapped
    return abs(turn) < 0.1 ? [.forward] : [.forward, turn > 0 ? .right : .left]
}

/// No ray gets through.
private struct ClosedProbe: PursuitProbe {
    func blocked(_ step: SIMD2<Int>) -> Bool { true }
    func wall(before player: SIMD2<Int>) -> Bool { false }
}

/// Every way is blocked, so it runs in a random direction. The reference run has no such place. Control 8 draws for
/// its fatigue, then for each of the twelve ways, then `Rng_Rand16() & 0xFFF`.
@Test(.needsDisc)
func combatLarvalStalkerCornered() throws {
    let assets = try LarvalStalkerAssets(TestDisc.library())
    var random = CombatRandom(seed: 1514)
    var larva = LarvalStalker(at: .zero, yaw: 0, player: [0, 0, 6000], assets: assets)
    let view = LarvalStalkerView(
        point: [0, 0, 6000], pace: 12000, radius: 1228, light: .day, held: false,
        step: CombatStep(delta: 164, control: 164))
    let scene = LarvalStalker.Surroundings(
        probe: ClosedProbe(), hidden: { false }, move: { CombatMove(offset: $0, height: 0, material: 1) })

    var ticks = 0
    while larva.control.state != .flee && ticks < 100 {
        _ = larva.advance(view, in: scene, random: &random)
        ticks += 1
    }
    try #require(larva.control.state == .flee && larva.control.wait == 0)

    var expected = random
    for _ in 0..<13 { _ = expected.rand16(.steering) }
    let heading = expected.rand16(.steering) & 4095
    _ = larva.advance(view, in: scene, random: &random)
    #expect(larva.control.heading == heading && larva.control.wait == 164)
}
