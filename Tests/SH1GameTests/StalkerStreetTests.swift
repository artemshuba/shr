import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func stalkerPractice(
    _ difficulty: CombatDifficulty = .normal, opponents: CombatOpponents = .stalkers
) throws -> World {
    var world = try World(map: TestDisc.map(.opening, loadStory: false), combatAssets: TestDisc.combatAssets())
    world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: opponents))
    return world
}

private extension CombatScene {
    var stalkers: [Stalker] { enemies.compactMap { $0 as? Stalker } }
}

/// Everything the two display rates must agree on.
private func snapshot(_ world: World) -> [Int] {
    guard let scene = world.combat, let player = world.visiblePlayer else { return [] }
    let harry = CombatSpace.native(player.position)
    var row = [
        scene.injury.health, scene.injury.pending, scene.injury.pin.map { $0.stage.rawValue } ?? -1,
        scene.injury.pin?.struggle ?? 0, harry.x, harry.y, harry.z, GroanerMovement.units(player.yaw),
        scene.target ?? -1, scene.finisher?.slot ?? -1, Int(scene.random.seed),
    ]
    for stalker in scene.stalkers {
        let p = stalker.positionQ12
        row += [
            p.x, p.y, p.z, stalker.state.yaw, stalker.state.state.rawValue,
            stalker.state.clock.playback.motion.rawValue, stalker.state.clock.playback.time, stalker.healthQ12,
            stalker.solid ? 1 : 0, stalker.state.grabbing ? 1 : 0,
        ]
    }
    return row
}

/// How deep two outer cylinders stand in each other, metres.
private func overlap(_ a: ActorCylinder, _ b: ActorCylinder) -> Float {
    a.radius + b.radius - simd_distance(a.point, b.point)
}

// Chase, swipe, grab, hold, escape and restart in the real street, compared
// at 30 and 120 Hz. One Stalker grabs at a time and the other swipes.
@Test(.needsDisc, arguments: CombatDifficulty.allCases)
func combatStalkerEncounter(_ difficulty: CombatDifficulty) throws {
    var world = try stalkerPractice(difficulty)
    var baseline: [[Int]]?
    for hz in [120, 30] {
        world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: .stalkers))
        var trace: [[Int]] = [], stages: [PlayerPin.Stage] = [], states: Set<StalkerControl.State> = []
        var press = false, depth: Float = 0, aims = 0
        for tick in 0..<(hz * 12) {
            // Both rates decide on the same 30 Hz grid.
            if tick.isMultiple(of: hz / 30) {
                press = world.combat?.injury.pin?.stage == .held && (tick * 15 / hz).isMultiple(of: 2)
            }
            world.advance(seconds: 1.0 / Double(hz), controls: press ? [.left] : [], running: false)
            let scene = try #require(world.combat), pair = scene.stalkers
            #expect(pair.count == 2 && pair.filter { $0.state.grabbing }.count <= 1)
            states.formUnion(pair.map(\.state.state))
            for stalker in pair {
                let hull = StalkerHull(stalker.state.clock, assets: stalker.assets)
                guard case .aim = hull.reach, let shape = hull.shape else { continue }

                aims += 1
                #expect(stalker.reach == -Int((shape.aim * 4096).rounded()))
            }
            depth = max(depth, overlap(pair[0].cylinder, pair[1].cylinder))
            if let pin = scene.injury.pin {
                if stages.last != pin.stage { stages.append(pin.stage) }
                #expect(pin.hold == .legs && scene.reaction == .legs && scene.phase == .lowered)
            }
            guard (tick + 1).isMultiple(of: hz / 30) else { continue }

            trace.append(snapshot(world))
            if stages.contains(.released) && scene.injury.pin == nil { break }
        }
        #expect(stages == [.held, .released], "\(difficulty)")
        #expect(states.isSuperset(of: [.wander, .chase, .swipe, .grab, .down]))
        #expect(world.combat?.injury.dead == false && aims > 0)
        #expect(depth < 0.02)

        let from = try #require(world.visiblePlayer).position
        for _ in 0..<(hz / 2) { world.advance(seconds: 1.0 / Double(hz), controls: [.backward], running: false) }
        #expect(simd_distance(from, try #require(world.visiblePlayer).position) > 0.2)
        if let baseline { #expect(trace == baseline, "\(difficulty)") } else { baseline = trace }
    }

    world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: .stalkers))
    #expect(world.combat?.hp == 100 && world.combat?.injury.pin == nil && world.combat?.status.enemies == 2)
    world.reset(combatRules: CombatRules())
    #expect(world.combat?.fullBody == nil && world.combat?.reaction == .torso)
}

// Regression of the wiring. Shots and swings find the current box, the body
// falls, bleeds with its own palette and leaves the street, which also ends the
// aim.
@Test(.needsDisc, arguments: [Weapon.handgun, .shotgun, .rifle, .hammer])
func combatStalkerWeapons(_ arm: Weapon) throws {
    var world = try stalkerPractice(.easy)
    var baseline: [[Int]]?
    for hz in [120, 30] {
        world.reset(combatRules: CombatRules(difficulty: .easy, opponents: .stalkers))
        world.combatKey(.select(arm), down: true)
        world.combatKey(.aim, down: true)
        var trace: [[Int]] = [], targets: Set<Int> = [], blood: Set<Int> = [], stale = 0
        for tick in 0..<(hz * 28) {
            // Fresh presses also break a hold.
            if tick >= hz * 2 / 5 { world.combatKey(.attack, down: (tick * 5 / hz).isMultiple(of: 2)) }
            world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
            let scene = try #require(world.combat)
            blood.formUnion(scene.effects.sprites.filter { !$0.smoke }.map(\.tile.palette))
            if (tick + 1).isMultiple(of: hz / 30) { trace.append(snapshot(world)) }

            // Harry notices on his next poll that the body is gone.
            if let target = scene.target {
                targets.insert(target)
                stale = scene.enemies[target].collidable ? 0 : stale + 1
                #expect(stale <= hz / 25 + 1)
            }
        }

        #expect(!targets.isEmpty && blood.contains(9), "\(arm)")
        #expect(world.combat?.status.enemies == 0, "\(arm)")
        #expect(world.combat?.figures.allSatisfy { $0 == nil } == true, "\(arm)")
        if let baseline { #expect(trace == baseline, "\(arm)") } else { baseline = trace }
    }
}

// Regression of the wiring. The Mumblers of the preset cry with their own
// samples and bleed red. Unlike a Stalker's, their bodies stay on the street,
// each in one pool of three stains.
@Test(.needsDisc)
func combatMumblerEncounter() throws {
    var world = try stalkerPractice(.easy, opponents: .mumblers)
    var baseline: [[Int]]?
    for hz in [120, 30] {
        world.reset(combatRules: CombatRules(difficulty: .easy, opponents: .mumblers))
        world.combatKey(.select(.shotgun), down: true)
        world.combatKey(.aim, down: true)
        var trace: [[Int]] = [], blood: Set<Int> = [], cues: Set<CombatCue> = []
        var stains: [Int: Set<Int>] = [:], cleared: Int?
        for tick in 0..<(hz * 24) {
            if tick >= hz * 2 / 5 { world.combatKey(.attack, down: (tick * 5 / hz).isMultiple(of: 2)) }
            world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
            let scene = try #require(world.combat)
            blood.formUnion(scene.effects.sprites.filter { !$0.smoke }.map(\.tile.palette))
            for pool in scene.effects.pools { stains[pool.owner, default: []].insert(pool.slot) }
            for sound in scene.sounds {
                if case .cue(let cue) = sound.sample { cues.insert(cue) }
            }
            if scene.status.enemies == 0 && cleared == nil { cleared = tick }
            if (tick + 1).isMultiple(of: hz / 30) { trace.append(snapshot(world)) }
        }

        // Far longer than the four seconds after which a Stalker is gone.
        #expect(try #require(cleared) < hz * 16)
        let scene = try #require(world.combat)
        #expect(scene.stalkers.count == 2 && scene.stalkers.allSatisfy { $0.healthQ12 <= 0 })
        #expect(scene.figures.count { $0?.fade == 0 } == 2)
        #expect(blood == [0])
        #expect(stains.count == 2 && stains.values.allSatisfy { $0.count == 3 })
        #expect(cues.contains(.mumblerNotice) && cues.contains(.mumblerHurt))
        #expect(cues.isDisjoint(with: [.stalkerNotice, .stalkerAttack, .stalkerHurt, .stalkerGrab]))
        if let baseline { #expect(trace == baseline) } else { baseline = trace }
    }
}

// A kick and a stomp do 1,000 HP to a fallen Stalker. Harry steps next to it
// in the running street scene. The camera stays on the lying body: vc_main.c
// 929 leaves IDs 7 to 9 out of its test for a knocked down enemy.
@Test(.needsDisc, arguments: [false, true])
func combatStalkerKick(_ hold: Bool) throws {
    var world = try stalkerPractice(.easy)
    world.combatKey(.select(.handgun), down: true)
    world.combatKey(.aim, down: true)
    var fallen: Int?
    for tick in 0..<(120 * 20) where fallen == nil {
        if tick >= 48 { world.combatKey(.attack, down: (tick / 24).isMultiple(of: 2)) }
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let scene = try #require(world.combat)
        guard scene.injury.pin == nil else { continue }

        fallen = scene.enemies.firstIndex { $0.lowAimPriority && $0.healthQ12 > 0 }
    }
    let slot = try #require(fallen)

    var scene = try #require(world.combat), player = try #require(world.visiblePlayer)
    let map = try TestDisc.map(.opening, loadStory: false), street = TownCollision(map: map)
    scene.stop()
    let body = scene.enemies[slot].body.center
    player.place(at: [body.x, body.z + 0.6], facing: 0, collision: street)

    // Without an aim, whose target the camera would follow in any case.
    var watched = scene, idle = CombatClock(), bystander = player
    watched.key(.aim, down: false)
    for _ in 0..<120 where watched.phase != .lowered {
        watched.tick(idle.next(raw: 34), player: &bystander, controls: [], running: false, collision: street)
    }
    #expect(watched.phase == .lowered && watched.enemies[slot].lowAimPriority)
    #expect(watched.enemies.contains { !$0.lowAimPriority && $0.healthQ12 > 0 })
    #expect(watched.cameraSubject(bystander, turnRate: 0, elapsed: 0).enemy?.slot == slot)

    var clock = CombatClock(), kicked = false, sounds: [Int] = []
    for tick in 0..<240 where scene.enemies[slot].healthQ12 > 0 {
        if tick == 60 { scene.key(.attack, down: true) }
        if tick == (hold ? 180 : 66) { scene.key(.attack, down: false) }
        scene.clearSounds()
        scene.tick(clock.next(raw: 34), player: &player, controls: [], running: false, collision: street)
        if let move = scene.finisher?.move {
            kicked = true
            #expect(move.slot == slot && move.action == (hold ? .stomp : .kick))
        }
        sounds += scene.sounds.map { $0.sample.id }
    }
    #expect(kicked && sounds.contains(CombatCue.finish.rawValue))
    #expect(scene.enemies[slot].healthQ12 == 0)
}

// Without input the drain and the other Stalker kill Harry. He falls out of the
// hold at once, unlike under a Romper.
@Test(.needsDisc)
func combatStalkerDeath() throws {
    var world = try stalkerPractice(.hard)
    var held = false
    for _ in 0..<(120 * 20) where world.combat?.injury.dead == false {
        held = world.combat?.injury.pin?.stage == .held
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }
    let scene = try #require(world.combat)
    #expect(held && scene.injury.dead && scene.injury.pin == nil && scene.reaction == .legs)
    #expect(scene.fall?.frame == 678 && scene.hp == 0)

    // Restart leaves neither the hold nor the mark of the grab behind.
    world.reset(combatRules: CombatRules(difficulty: .hard, opponents: .stalkers))
    #expect(world.combat?.stalkers.contains { $0.state.grabbing } == false && world.combat?.hp == 100)
}

/// Two bodies set into each other move apart, and neither goes through Harry.
@Test(.needsDisc)
func combatStalkerBodies() throws {
    let assets = try StalkerAssets(TestDisc.library()), street = try combatStreet()
    var random = CombatRandom(seed: 1514), clock = CombatClock()
    let harry = SIMD3(5000, 0, -9000)
    var pair = [SIMD3(5000, 0, -20000), SIMD3(5400, 0, -20300)].map {
        Stalker(at: $0, yaw: 0, spawn: .hunting, difficulty: .normal, assets: assets)
    }
    let start = overlap(pair[0].cylinder, pair[1].cylinder)
    var apart: Int?, depth: Float = 0, nearest = Float.infinity
    for tick in 0..<(120 * 8) {
        let step = clock.next(raw: 34)
        let view = StalkerView(
            point: harry, yaw: 0, lead: .zero, noise: 0, light: .day, alive: true, protected: true, held: true,
            step: step)
        for i in pair.indices {
            let scene = Stalker.Surroundings(
                harry: .harry(CombatSpace.world(harry)), collision: street, others: [pair[1 - i].cylinder],
                camera: CameraPose(position: .zero, yaw: 0, pitch: 0), targeted: false)
            _ = pair[i].advance(view, in: scene, random: &random)
            nearest = min(nearest, -overlap(pair[i].cylinder, scene.harry))
        }

        let now = overlap(pair[0].cylinder, pair[1].cylinder)
        if now <= 0 && apart == nil { apart = tick }
        if apart != nil { depth = max(depth, now) }
    }

    // One poll moves a body at most this far into another before the push, and the root of the original is up to
    // 0.8 percent short.
    let tolerance: Float = 0.025
    #expect(start > 0.19 && apart != nil)
    #expect(depth < tolerance && nearest > -tolerance)
}

// Harry's run moves the point that the Stalkers head for ahead of him.
@Test(.needsDisc)
func combatStalkerLead() throws {
    var world = try stalkerPractice()
    var ahead = 0
    for tick in 0..<240 {
        let from = try #require(world.visiblePlayer).position
        world.advance(seconds: 1.0 / 120, controls: [.backward], running: true)
        let scene = try #require(world.combat), to = try #require(world.visiblePlayer).position
        let harry = CombatSpace.native(to), way = CombatSpace.native(to) &- CombatSpace.native(from)
        guard tick > 60, way != .zero else { continue }

        for stalker in scene.stalkers where stalker.state.state == .chase {
            let lead = SIMD2(stalker.state.target.x - harry.x, stalker.state.target.y - harry.z)
            if lead.x * way.x + lead.y * way.z > 0 { ahead += 1 }
        }
    }
    #expect(ahead > 60)
}

// Stalker_Control_10. The dead body stays solid while Harry aims at it, and
// MAP7_S02 takes it off the street either way.
@Test(.needsDisc, arguments: [false, true])
func combatStalkerCorpse(_ targeted: Bool) throws {
    let assets = try StalkerAssets(TestDisc.library()), street = try combatStreet()
    var random = CombatRandom(seed: 1514), clock = CombatClock()
    var stalker = Stalker(at: [5000, 0, -20000], yaw: 0, spawn: .hunting, difficulty: .easy, assets: assets)
    let harry = SIMD3(5000, 0, -9000)
    stalker.hit(1000 * 4096, push: .zero)

    var dead = 0, released = 0, fade: Float = 0
    for _ in 0..<(120 * 15) where stalker.figure != nil {
        let view = StalkerView(
            point: harry, yaw: 0, lead: .zero, noise: 0, light: .day, alive: true, protected: true, held: true,
            step: clock.next(raw: 34))
        let scene = Stalker.Surroundings(
            harry: .harry(CombatSpace.world(harry)), collision: street, others: [],
            camera: CameraPose(position: .zero, yaw: 0, pitch: 0), targeted: targeted)
        _ = stalker.advance(view, in: scene, random: &random)
        guard let figure = stalker.figure else { break }

        if stalker.state.state == .dead { dead += 1 }
        if !stalker.solid { released += 1 }
        // timer_C6 comes off the tint, so the body fades for all of its four seconds.
        #expect(figure.fade >= fade && figure.fade - fade < 0.003)
        fade = figure.fade
    }
    #expect(dead > 120 && (targeted ? released == 0 : released > 120))
    #expect(fade > 0.99)
    #expect(stalker.figure == nil && stalker.healthQ12 == -1 && !stalker.collidable)
}
