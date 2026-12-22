import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatBanks() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let assets = try CombatAssets(disc)
    let hero = assets.hero
    let shape = assets.dogCollision.shape(PoseSample(frame: 363))
    #expect(shape.top == 3031.0 / 4096 && shape.radius == 573.0 / 4096)
    #expect(shape.offset == SIMD2<Float>(81,491) / 4096)
    let mid = assets.dogCollision.shape(PoseSample(frame: 363, next: 364, fraction: 0.5))
    #expect(mid.offset.x == 60.0 / 4096)
    #expect(assets.dogCollision.shape(PoseSample(frame: 214)).top == 3194.0 / 4096)
    for weapon in Weapon.allCases {
        let arm = assets[weapon]
        func sample(_ frame: Int) -> [SIMD3<Float>] {
            arm.vertices(hero: hero, locomotion: PoseSample(frame: 503), from: nil, blend: 1,
                         upper: PoseSample(frame: frame), weight: 1, pitch: 0).item
        }
        let moving = arm.vertices(hero: hero, locomotion: PoseSample(frame: 26), from: nil, blend: 1,
                                  upper: nil, weight: 1, pitch: 0, running: true)
        let base = hero.positions(frame: 26)
        // The extra hand submeshes are at the end of the ILM sequence.
        #expect(moving.hero.prefix(60) == base.prefix(60))
        #expect(moving.hero != base)
        #expect(arm.impact.count > 44 && arm.impact != arm.attack)
        let ready = sample(579)
        #expect(!ready.isEmpty && ready.count == arm.model.uvs.count)
        #expect(ready != sample(600))
        #expect(arm.attack.count > 44 && (arm.reload != nil) == (weapon != .pipe))
    }
}

/// Empty floor keeps the actors at known distances while their clocks run.
private struct RangeFixture {
    let collision: TownCollision
    var player: TownPlayer
    var scene: CombatScene

    init(distance: Float, blocked: Bool = false) {
        let wall = StreetBarrier(start: [-10,-148], end: [-3,-148], radius: 0.1, height: 2)
        collision = TownCollision(map: MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [],
                                               barriers: blocked ? [wall] : [], foliage: nil, location: .opening,
                                               batches: [], instances: 0))
        let rig = CombatRig(body: { dog in
            BodyVolume(center: dog.position + [0,0.6,0], bottom: 0.3, top: 0.8, radius: 0.25)
        }, grip: { player, _, _, _ in
            let hand = player.position + [0,0.8,0]
            return (hand, hand + [0,-0.2,0.75])
        })
        scene = CombatScene(collision: collision, rig: rig, spawns: [[-5.5,-146], [-25,-143]])
        player = TownPlayer(collision: collision)
        player.place(at: scene.dogs[0].point - [0, distance], facing: .pi, collision: collision)
    }

    mutating func tap(_ key: CombatKey) {
        scene.key(key, down: true)
        scene.key(key, down: false)
    }

    mutating func advance(_ ticks: Int) {
        for _ in 0..<ticks {
            scene.sound = nil
            scene.tick(player: &player, controls: [], running: false, collision: collision)
        }
    }
}

// ae9ba34 EUR HARRY_WEAPON_ANIM_INFOS 79/81/83/85. The fixture
// starts on key 570. 10 keys at 35 Hz + 11 at 40 Hz cost 35 + 33 ticks.
@Test func combatHandgunContactAndReload() {
    var f = RangeFixture(distance: 2)
    f.tap(.attack)
    f.advance(68)
    #expect(f.scene.upper.frame == 592)
    #expect(f.scene.status.rounds == 15)
    f.advance(1)
    #expect(f.scene.upper.frame == 594)
    // Handgun draws spread radius, pellet offset and ring angle before
    // Combat_HitApply draws 3555, giving floor((18432 - 3555)/4) = 3719.
    #expect(f.scene.status.rounds == 14)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - 100 * 3719)
    f.advance(1)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - 100 * 3719)
    #expect(f.scene.sound == nil)
    f.tap(.reload)
    f.advance(52)
    #expect(f.scene.upper.frame == 605)
    f.advance(147)
    #expect(f.scene.sound == nil)
    f.advance(1)
    if case .reload(.handgun) = f.scene.sound {} else { Issue.record("Missing reload sound") }
    f.advance(67)
    #expect(f.scene.status.rounds == 14)
    f.advance(1)
    #expect(f.scene.status.rounds == 15)
    #expect(!f.scene.status.reloading)
}

@Test func combatOcclusionRangeAndStop() {
    for (distance, wall) in [(Float(6), true), (13, false)] {
        var f = RangeFixture(distance: distance, blocked: wall)
        f.tap(.attack)
        f.advance(80)
        #expect(f.scene.status.rounds == 14)
        #expect(f.scene.dogs.allSatisfy { $0.hp == 210 })
    }
    var f = RangeFixture(distance: 6)
    f.scene.key(.attack, down: true)
    f.advance(10)
    f.scene.stop()
    f.advance(200)
    #expect(f.scene.status.rounds == 15)
    #expect(f.scene.phase == .lowered)
}

@Test func combatPipeWindows() {
    for heavy in [false, true] {
        var f = RangeFixture(distance: 1)
        f.tap(.select(.pipe))
        f.scene.key(.attack, down: true)
        if !heavy { f.scene.key(.attack, down: false) }
        f.advance(33) // 12 keys at 45 Hz
        #expect(f.scene.upper.frame == (heavy ? 584 : 637))
        f.advance(heavy ? 57 : 41)
        #expect(f.scene.dogs[0].hp == 210)
        f.advance(1)
        #expect(f.scene.upper.frame == (heavy ? 596 : 644))
        // The slow swing lands after the bite on tick 80. The bite
        // consumes the first damage roll, so the heavy hit uses the second.
        #expect(f.scene.hp == (heavy ? 90 : 100))
        let damage = heavy ? 90 * 3904 : 70 * 4128
        #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - damage)
        f.advance(30)
        #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - damage)
    }
}

@Test func combatPelletPattern() {
    // At 7 m a 2 m radius and 4 m height cover the whole 170-unit cone.
    let body = BodyVolume(center: [0,0,-7], bottom: -2, top: 2, radius: 2)
    let trace = CombatTrace(bodies: [body], collision: RangeFixture(distance: 7).collision)
    var random = ShotSpread()
    let hits = random.fire(weapon: .shotgun, aim: [0,0,-1], ticks: 0, distance: 7,
                           trace: trace, from: .zero)
    #expect(hits.count == 12)
    for axis in 0...1 {
        #expect(hits.contains { $0.point[axis] < 0 })
        #expect(hits.contains { $0.point[axis] > 0 })
    }
}

@Test func combatShotgunMagazine() {
    var f = RangeFixture(distance: 2)
    f.tap(.select(.shotgun))
    f.scene.key(.attack, down: true)
    f.advance(75)
    #expect(f.scene.status.rounds == 5)
    // Seed 1514, target 2 m away and 0.2 m below hand. Intersect
    // the 341-unit ring with the 0.25 m cylinder. Only zero-based
    // pellets 1, 6, 9 and 10 roll damage, shifting subsequent draws.
    let damage = 50 * (3864 + 4146 + 4215 + 4098)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - damage)
    #expect(f.scene.dogs[1].hp == 210)
    f.advance(300)
    #expect(f.scene.status.rounds == 0)
    f.advance(60)
    #expect(f.scene.status.reloading)
    f.scene.stop()
    f.advance(262)
    #expect(f.scene.status.rounds == 6)
    f.advance(1)
    #expect(f.scene.status.rounds == 6)
}

@Test func combatBiteAndDeath() {
    var f = RangeFixture(distance: 0.9)
    // Alert, enter windup, play 17 keys at 54 Hz, then 8 at 24 Hz.
    f.advance(2 + 38 + 39)
    #expect(f.scene.dogs[0].sample.frame == 221)
    #expect(f.scene.hp == 100)
    f.advance(1)
    #expect(f.scene.dogs[0].sample.frame == 222)
    #expect(f.scene.hp == 90)
    f.advance(10)
    #expect(f.scene.hp == 90)
    f.advance(2400)
    #expect(f.scene.hp == 0)
    #expect(f.scene.fall?.frame == 456)
    f.tap(.attack)
    f.advance(80)
    #expect(f.scene.status.rounds == 15)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCrashSite() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let map = try disc.map(.opening, loadStory: false)
    #expect(map.media == nil && map.cheryl == nil)
    var world = try World(map: map, combatAssets: CombatAssets(disc))
    let spawn = world.visiblePlayer?.position
    var walking = world
    for _ in 0..<12 { walking.advance(seconds: 1.0 / 60, controls: [.forward], running: false) }
    #expect(walking.visiblePlayer?.action == .walk && walking.combat?.overlay == nil)
    walking.advance(seconds: 1.0 / 60, controls: [.forward], running: true)
    #expect(walking.visiblePlayer?.action == .run && walking.combat?.overlay == nil)
    walking.combatKey(.aim, down: true)
    walking.advance(seconds: 1.0 / 60, controls: [.forward], running: false)
    #expect(walking.combat?.overlay != nil)
    #expect(world.blackOpacity == 0 && !world.inCutscene && world.cheryl == nil)
    var slowDisplay = world
    slowDisplay.combatKey(.attack, down: true)
    for _ in 0..<150 { slowDisplay.advance(seconds: 1.0 / 30, controls: [], running: false) }
    world.combatKey(.attack, down: true)
    for _ in 0..<300 { world.advance(seconds: 1.0 / 60, controls: [], running: false) }
    #expect(world.combat?.status.enemies == 0)
    #expect(world.combat?.status == slowDisplay.combat?.status)
    #expect(world.combat?.upper == slowDisplay.combat?.upper)
    #expect(world.combat?.dogs.map { $0.position } == slowDisplay.combat?.dogs.map { $0.position })
    world.reset()
    #expect(world.combat?.status.enemies == 2 && world.combat?.status.rounds == 15)
    #expect(world.visiblePlayer?.position == spawn)
    for _ in 0..<200 {
        world.advance(seconds: 1.0 / 60, controls: [.forward], running: true)
        #expect(!world.inCutscene && world.cheryl == nil)
    }
    let player = try #require(world.visiblePlayer)
    #expect(player.position.z > -144)
    #expect(world.combat?.status.rounds == 15)
}

// ae9ba34 EUR rng.c + player_control.c Rng_RandQ12, seed 1514.
// Start with the top 15 bits of each LCG state, XOR with twice that value.
@Test func combatSpreadAndContact() {
    var random = ShotSpread()
    #expect((0..<4).map { _ in random.randomQ12() } == [1918,2814,2436,3555])
    #expect(ShotSpread.handgunRadius(ticks: 0, distance: 2) == 0)
    #expect(ShotSpread.handgunRadius(ticks: 60, distance: 4) == 60)
    #expect(ShotSpread.handgunRadius(ticks: 60, distance: 4.01) == 119)
    #expect(ShotSpread.handgunRadius(ticks: 150, distance: nil) == 68)
    #expect(ShotSpread.handgunRadius(ticks: 240, distance: 5) == 17)
    #expect(ShotSpread.handgunRadius(ticks: 360, distance: 5) == 17)

    // First random pair scales the initial 119 to 55 then 37 angle
    // units. At six metres the vertical miss exceeds 0.30 m. Holding
    // for two seconds reduces the same offset to four units.
    var quick = RangeFixture(distance: 6)
    quick.tap(.attack)
    quick.advance(69)
    #expect(quick.scene.dogs[0].hp == 210)
    #expect(quick.scene.effects.sprites.allSatisfy { $0.smoke })
    var careful = RangeFixture(distance: 6)
    careful.scene.key(.aim, down: true)
    careful.advance(309)
    careful.tap(.attack)
    careful.advance(1)
    #expect(careful.scene.dogs[0].hp < 210)

    let body = BodyVolume(center: [0,0.5,-4], bottom: 0.3, top: 0.8, radius: 0.25)
    #expect(body.contact(from: [0,1,0], along: [0,0,-12]) == nil)
    #expect(body.contact(from: [0,0.5,0], along: [0,0,-12]) == 0.3125)
    let collision = RangeFixture(distance: 5).collision
    let farther = BodyVolume(center: [0,0.5,-7], bottom: 0.3, top: 0.8, radius: 0.25)
    let trace = CombatTrace(bodies: [farther, body], collision: collision)
    #expect(trace.first(from: [0,0.5,0], along: [0,0,-12])?.index == 1)
    #expect(trace.lock(from: [0,0.5,0], yaw: 0, previous: nil) == 1)
    #expect(trace.lock(from: [0,0.5,0], yaw: .pi / 3, previous: 1) == nil)
    let near = BodyVolume(center: [1,0.5,-2], bottom: 0.3, top: 0.8, radius: 0.25)
    let pair = CombatTrace(bodies: [near, body], collision: collision)
    #expect(pair.lock(from: [0,0.5,0], yaw: 0, previous: nil) == 1)
    #expect(pair.lock(from: [0,0.5,0], yaw: 0, previous: 0) == 0)
    #expect(pair.lock(from: [0,0.5,9], yaw: 0, previous: nil) == nil)
}

@Test func combatEffectsLifetime() {
    var f = RangeFixture(distance: 2)
    f.tap(.attack)
    f.advance(68)
    #expect(f.scene.effects.flash == nil)
    f.advance(1)
    #expect(f.scene.effects.flash != nil)
    #expect(f.scene.effects.sprites.filter { $0.smoke }.count == 3)
    #expect(f.scene.effects.sprites.filter { !$0.smoke }.count == 3)
    f.advance(5)
    #expect(f.scene.effects.flash != nil)
    f.advance(1)
    #expect(f.scene.effects.flash == nil)
    f.advance(155)
    #expect(f.scene.effects.sprites.isEmpty)
    var miss = RangeFixture(distance: 6, blocked: true)
    miss.tap(.select(.shotgun))
    miss.tap(.attack)
    miss.advance(75)
    #expect(miss.scene.effects.flash?.shotgun == true)
    #expect(miss.scene.effects.sprites.count == 5)
    #expect(miss.scene.effects.sprites.allSatisfy { $0.smoke })
}
