import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Game

private func arena(_ rules: CombatRules? = nil) throws -> World {
    World(
        map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: try TestDisc.combatAssets(), rules: rules)
}

extension World {
    fileprivate mutating func wait(updates: Int, controls: Set<Control> = [], running: Bool = false) {
        for _ in 0..<updates { advance(seconds: 1.0 / 120, controls: controls, running: running) }
    }
}

/// Every opponent has a place, and every place that has opponents starts with one of its own.
@Test func opponentsHaveTheirPlace() {
    let bosses: [CombatOpponents: Location] = [
        .splitHead: .boilerRoom, .twinfeeler: .mall, .floatstinger: .roof, .monsterCybil: .carousel,
        .monsterIncubator: .nowhere, .incubus: .nowhere,
    ]
    for opponents in CombatOpponents.allCases { #expect(opponents.location == bosses[opponents] ?? .opening) }
    for (boss, location) in bosses {
        // The last room starts with the first of its two bosses.
        #expect(CombatOpponents.first(at: location) == (boss == .incubus ? .monsterIncubator : boss))
        #expect(!Location.places.contains(location))
    }
    #expect(CombatOpponents.first(at: .opening) == .groaners)
}

/// MAP_POINTS[0], in the light of the pit, with the boss of chara_spawns.h on the other side.
@Test(.needsDisc) func arenaStart() throws {
    var world = try arena()
    #expect(simd_distance(world.player.position, [19.72, 0, 23.1]) < 0.001 && world.player.yaw == 0)
    #expect(!world.openingAmbience && world.snowflakes.isEmpty && world.wheelMix == nil && world.pitMix != nil)
    let status = try #require(world.combatStatus)
    #expect(status.enemies == 1 && status.hp == 100 && !status.isOver && status.flashlight == nil)

    // Not a whole second, after which the first wave of the lamp is back at its start.
    world.wait(updates: 100)
    #expect(world.player.floorMaterial == 11 && world.player.position.y == 0)
    #expect(world.controlling && world.combat?.night?.enemyLight == .lamp)

    // The rings turn and the lamp flickers.
    #expect(world.pit?.wheelYaw != 0 && world.combat?.night?.environment.spot != 7372 * 5529 / 4096)

    // The street needs its own settings for the night, the room does not.
    world.toggleFlashlight()
    #expect(world.combatStatus?.flashlight == nil && world.combat?.night?.isOn == true)
}

/// The settings of the last fight go along to the arena and stay after a restart.
@Test(.needsDisc) func arenaKeepsTheRules() throws {
    let rules = CombatRules(difficulty: .hard, opponents: .splitHead)
    var world = try arena(rules)
    #expect(world.combatStatus?.rules == rules)
    world.wait(updates: 200, controls: [.forward], running: true)
    world.reset()
    #expect(world.combatStatus?.rules == rules)
    #expect(simd_distance(world.player.position, [19.72, 0, 23.1]) < 0.001)
}

/// The inner square of the collision, 3021...7066 by 3328...7373 in Q8, and the pit with a radius of 508.
@Test(.needsDisc) func arenaWalls() throws {
    let start = try arena()
    let radius = 0.3 as Float, margin = 0.05 as Float
    let low = SIMD2<Float>(3021, 10240 - 7373) / 256, high = SIMD2<Float>(7066, 10240 - 3328) / 256
    let pit = SIMD2(FirePit.center.x, FirePit.center.z)
    for step in 0..<16 {
        let angle = Float(step) * .pi / 8, direction = SIMD2(cos(angle), sin(angle))
        // From the wall inward, and back out.
        var point = SIMD2<Float>(15, 23)
        for _ in 0..<400 {
            point = start.collision.move(point, direction * 0.05)
            #expect(simd_distance(point, pit) > 508.0 / 256 - margin)
            #expect(simd_reduce_min(point - low) > radius - 0.2 && simd_reduce_min(high - point) > radius - 0.2)
        }
    }
    #expect(start.collision.ground([15, 23]) == 0)
}

/// Harry runs into the pit and around it. The camera stays in the room.
@Test(.needsDisc) func arenaRun() throws {
    var world = try arena()
    let pit = SIMD2(FirePit.center.x, FirePit.center.z)
    var nearest = Float.infinity
    for _ in 0..<900 {
        world.wait(updates: 1, controls: [.forward], running: true)
        let player = SIMD2(world.player.position.x, world.player.position.z)
        nearest = min(nearest, simd_distance(player, pit))
        #expect((7...33).contains(world.camera.position.x) && (6...32).contains(world.camera.position.z))
        #expect(world.camera.position.y < 6.5)
    }
    #expect(nearest > 1.9 && nearest < 2.6, "\(nearest)")
}

/// The lamp hangs over the pit. A shot adds Q12(0.3) to its preset for one picture, before the flicker.
@Test(.needsDisc) func arenaShotLightsTheRoom() throws {
    let lamp = try #require(try TestDisc.map(.boilerRoom, loadStory: false).lamp)
    var light = NightLight(lamp: lamp), clock = NativeSteps()
    light.advance(clock.next(), flash: false)
    #expect(light.environment == light.steady)
    light.advance(clock.next(), flash: true)
    let intensity = light.steady.spot * 4096 / lamp.environment.spot
    #expect(abs(light.environment.spot - light.steady.spot - 1228 * intensity / 4096) <= 2)
    #expect(light.environment.world == lamp.environment.world && light.enemyLight == .lamp)
}
