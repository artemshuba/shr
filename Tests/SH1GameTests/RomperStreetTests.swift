import Foundation
import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Who may collide with JACK, from Romper_Update as
/// built for DamageReplay and the original Collision_CollidableCharasGet, EUR
/// romper.c and collision.c 443–507 at ae9ba34, compiled for the host. Ten seconds from each start, seed 1514,
/// no walls. The sweep connects at once in the cases with a hold, and Harry
/// is reported free after three seconds. Q12 seconds.
private struct SolidReplay {
    var difficulty = CombatDifficulty.normal
    var jumps = true
    var held = true
    var free = Int.max
    var hits: [(at: Int, points: Int)] = []
    var aimed = 0

    static let cases = [
        Self(jumps: false, held: false),
        Self(free: 12000),
        Self(free: 12000, hits: [(6000, 20)]),
        Self(hits: [(6000, 2000)]),
        Self(hits: [(6000, 350), (20000, 1000)], aimed: 24000),
        Self(jumps: false, held: false, hits: [(1, 300), (12000, 1000)], aimed: 24000),
        Self(difficulty: .hard, jumps: false, held: false, hits: [(1, 2000)]),
    ]

    func run(hz: Int, assets: RomperAssets) -> UInt32 {
        var random = CombatRandom()
        var health = RomperHealth(difficulty, random: &random)
        var jack = RomperControl(yaw: 0, assets: assets)
        jack.control = jumps ? .leap : .chase
        jack.clock = RomperPlayback(jumps ? .leap : .run, tracks: assets.tracks, key: jumps ? 3 : 117)
        jack.speed = jumps ? 6000 : 5000
        jack.locked = jumps
        jack.cooldown = jumps
        var p = SIMD3(0, jumps ? -300 : 0, 0), phase = 0, next = 0, check: UInt32 = 0
        let harry = SIMD3(0, 0, jumps ? 3000 : 20000)

        for tick in 0..<(hz * 10) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            while next < hits.count && now + 1 >= hits[next].at {
                health.hit(hits[next].points * 4096)
                next += 1
            }

            let view = RomperView(
                player: RomperTarget(point: harry), noise: 0, difficulty: difficulty,
                canLeap: false, step: CombatStep(delta: dt, control: poll ? 164 : 0))
            health.receive(&jack, player: [harry.x, harry.z], difficulty: difficulty)
            switch jack.control {
            case .leap:
                if jack.leap(from: p, to: view.player, delta: dt) != nil && held {
                    jack.catchPlayer(from: p, player: view.player) { $0 }
                }
            case .recoil: jack.recoil(delta: dt, assets: assets)
            case .tumble: health.tumble(&jack, delta: dt, assets: assets, difficulty: difficulty, random: &random)
            case .retire: health.retire(&jack, at: p, targeted: now < aimed, random: &random) { _, _, _, _ in }
            case .pin: _ = jack.pin(at: p, holding: now < free, delta: dt, random: &random)
            case .release: if poll { jack.release(random: &random) }
            default: jack.pursue(view, from: p, probe: EmptyStreet(), assets: assets, random: &random) { false }
            }

            let move = CombatMove(offset: jack.travel(delta: dt, gravity: (dt * 40141) >> 12), height: 0, material: 1)
            p = jack.integrate(at: p, move: move, playerHeight: 0, delta: dt)
            jack.animate(delta: dt, assets: assets)

            let solid = jack.passable ? 0 : 1
            let status = jack.clock.motion.rawValue * 2 + (jack.clock.active ? 1 : 0)
            for v in [jack.control.rawValue, status, solid, solid, health.amount, health.down ? 1 : 0] {
                check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
            }
        }

        return check
    }
}

private struct EmptyStreet: PursuitProbe {
    func blocked(_ step: SIMD2<Int>) -> Bool { false }
    func wall(before player: SIMD2<Int>) -> Bool { false }
}

@Test(.needsDisc)
func combatRomperSolid() throws {
    let assets = try RomperAssets(TestDisc.library())
    let expected: [Int: [UInt32]] = [
        25: [0x16a1b374, 0xa0eca50b, 0x3bcee50b, 0x98b3101b, 0x9f2988bd, 0x8465c3e7, 0x8405bf06],
        120: [0xcb67efbc, 0xcc26d920, 0x1126d920, 0xe9a3b382, 0xced1cf0c, 0xc8d40c97, 0xd16529e5],
    ]
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        for (i, q) in SolidReplay.cases.enumerated() {
            #expect(q.run(hz: hz, assets: assets) == checks[i], "State \(i) at \(hz) Hz")
        }
    }
}

/// func_8007F95C, Math_Distance2dCheck and Math_ShortestAngleGet, EUR
/// player_control.c 8715–8849 and npc_main.c 473–512 at ae9ba34, compiled
/// for the host with a rounded arctangent. A standing Groaner is in slot 1,
/// JACK in slot 2. 40,000 offsets, most of them within 0.025 m of the 0.85 m
/// radius, near the 0.3 m height limit and near both ends of the angle.
@Test(.needsDisc)
func combatRomperFinish() throws {
    let assets = try RomperAssets(TestDisc.library())
    let street = try combatStreet()
    var random = CombatRandom()
    let origin = SIMD3(5000, -700, -9000)
    var jack = Romper(at: [0, 0, -20000], yaw: 0, difficulty: .normal, assets: assets, random: &random)
    let groaner = Groaner(
        [500, 500], collision: street,
        stats: GroanerStats(healthQ12: 409600, speedQ12: 3276))

    var clock = CombatClock()
    func run(seconds: Int, targeted: Bool = true) {
        for _ in 0..<(120 * seconds) {
            let view = RomperView(
                player: RomperTarget(point: .zero), noise: 0, difficulty: .normal,
                canLeap: false, step: clock.next(raw: 34))
            _ = jack.advance(
                view, harry: .harry([0, 0, 0]), struck: false, collision: street, others: [],
                targeted: targeted, random: &random)
        }
    }

    // Standing, knocked down, dead under the aim, gone.
    var states = [jack]
    jack.hit(jack.healthQ12 - 1)
    run(seconds: 4)
    states.append(jack)
    jack.hit(1)
    run(seconds: 2)
    states.append(jack)
    run(seconds: 1, targeted: false)
    states.append(jack)
    #expect(
        states.map(\.healthQ12).suffix(3) == [1, 0, -1] && states.map(\.health.down) == [false, true, false, false])

    let expected: [(hits: Int, check: UInt32)] = [(0, 0), (8847, 0xd9389cef), (0, 0), (0, 0)]
    for (state, expected) in zip(states, expected) {
        let enemies: [any CombatEnemy] = [groaner, state]
        let shift = SIMD3(Float(state.positionQ12.x), 0, -Float(state.positionQ12.z)) / 4096 - CombatSpace.world(origin)
        var seed: UInt32 = 77, check: UInt32 = 0, hits = 0
        func draw(_ n: Int) -> Int {
            seed = seed &* 1664525 &+ 1013904223
            return Int(seed >> 12) % n
        }

        for _ in 0..<40000 {
            let angle = draw(4096), range = draw(4) != 0 ? 3381 + draw(200) : draw(5000)
            let x = draw(1601) - 800, z = draw(1601) - 800
            let dy = draw(3) != 0 ? draw(2001) - 1000 : (draw(2) != 0 ? 1 : -1) * (1226 + draw(4))
            let harry = SIMD3(
                origin.x + x + CombatAngles.rounded(range, angle), origin.y + dy,
                origin.z + z + CombatAngles.rounded(range, angle + 1024))
            let yaw =
                draw(2) != 0
                ? angle + 2048 + draw(4096)
                : angle + 2048 + (draw(2) != 0 ? 1024 : -1280) + draw(5) - 2
            var from = CombatSpace.world(harry) + shift
            from.y = state.position.y - Float(dy) / 4096
            let move = FinishingMove.select(
                from: from, yaw: Float(yaw & 4095) * .pi / 2048, changingGait: false,
                aimedGun: false, held: false, enemies: enemies
            ) { actor in
                let point = actor.position + SIMD3(Float(x), 0, -Float(z)) / 4096
                return BodyVolume(center: point, bottom: 0, top: 1, radius: 0.2)
            }
            let hit = move == nil ? 0 : 1
            #expect(move == nil || move?.slot == 1)
            check = check &* 31 &+ UInt32(hit)
            hits += hit
        }
        #expect(hits == expected.hits && check == expected.check)
    }
}

private extension CombatAngles {
    /// The reference rounds the product, not the sine.
    static func rounded(_ range: Int, _ angle: Int) -> Int {
        Int((Double(range) * sin(Double(angle) * .pi / 2048)).rounded(.toNearestOrAwayFromZero))
    }
}

private func romperPractice(_ difficulty: CombatDifficulty = .normal) throws -> World {
    var world = try World(map: TestDisc.map(.opening, loadStory: false), combatAssets: TestDisc.combatAssets())
    world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: .rompers))
    return world
}

private extension CombatScene {
    func romper(_ slot: Int) -> Romper? {
        enemies[slot] as? Romper
    }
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
    for case let jack as Romper in scene.enemies {
        let p = jack.positionQ12
        row += [
            p.x, p.y, p.z, jack.state.yaw, jack.state.control.rawValue, jack.state.clock.motion.rawValue,
            jack.state.clock.time,
            jack.healthQ12, jack.solid ? 1 : 0, jack.state.locked ? 1 : 0,
        ]
    }
    return row
}

// Regression of the wiring. Shots and swings find the current box, and Harry
// never locks on a JACK nothing can touch. On Easy he lives through the
// first two holds, so each weapon gets its hits in.
@Test(
    .needsDisc,
    arguments: [Weapon.handgun, .shotgun, .rifle, .hammer])
func combatRomperWeapons(_ arm: Weapon) throws {
    var world = try romperPractice(.easy)
    var baseline: [[Int]]?
    for hz in [120, 30] {
        world.reset(combatRules: CombatRules(difficulty: .easy, opponents: .rompers))
        world.combatKey(.select(arm), down: true)
        world.combatKey(.aim, down: true)
        var trace: [[Int]] = [], targets: Set<Int> = [], down = false, spray = false, pool = false
        for tick in 0..<(hz * 14) {
            // Fresh presses also break a hold.
            if tick >= hz * 2 / 5 { world.combatKey(.attack, down: (tick * 5 / hz).isMultiple(of: 2)) }
            world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
            let scene = try #require(world.combat)
            if let target = scene.target {
                targets.insert(target)
                #expect(scene.enemies[target].collidable)
            }
            down = down || scene.enemies.contains(where: \.lowAimPriority)
            spray = spray || scene.effects.sprites.contains { !$0.smoke && $0.tile.palette == 0 }
            pool = pool || !scene.effects.stains.isEmpty
            if (tick + 1).isMultiple(of: hz / 30) { trace.append(snapshot(world)) }
        }
        #expect(!targets.isEmpty && spray && pool, "\(arm)")
        #expect(down, "\(arm)")
        if arm == .rifle { #expect(world.combat?.status.enemies == 0) }
        if let baseline { #expect(trace == baseline, "\(arm)") } else { baseline = trace }
    }
}

// A kick and a stomp do 1,000 HP to a fallen JACK. Harry steps next to him
// in the running street scene, while the other JACK leaves him alone.
@Test(.needsDisc, arguments: [false, true])
func combatRomperKick(_ hold: Bool) throws {
    var world = try romperPractice(.easy)
    world.combatKey(.select(.handgun), down: true)
    world.combatKey(.aim, down: true)
    var fallen: Int?
    for tick in 0..<(120 * 60) where fallen == nil {
        if tick >= 48 { world.combatKey(.attack, down: (tick / 24).isMultiple(of: 2)) }
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let scene = try #require(world.combat)
        guard scene.injury.pin == nil, !scene.enemies.contains(where: \.leaping) else { continue }

        // The other JACK would jump at Harry during the kick, so it has to be dead.
        fallen = scene.enemies.indices.first { slot in
            scene.enemies[slot].lowAimPriority && scene.enemies[slot].healthQ12 > 100 * 4096
                && scene.enemies.indices.allSatisfy { $0 == slot || scene.enemies[$0].healthQ12 <= 0 }
        }
    }
    let slot = try #require(fallen)

    var scene = try #require(world.combat), player = try #require(world.visiblePlayer)
    let map = try TestDisc.map(.opening, loadStory: false), street = TownCollision(map: map)
    scene.stop()
    let body = try #require(scene.romper(slot)).body.center
    player.place(at: [body.x, body.z + 0.6], facing: 0, collision: street)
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

/// The renderer's own call can sample every key and link of the hold.
private func posed(_ scene: CombatScene, in world: World) -> Bool {
    guard let assets = world.combatAssets, let action = scene.fullBody else { return false }

    let pose = assets[scene.weapon].vertices(
        hero: assets.hero, locomotion: action, from: scene.actionFrom,
        blend: scene.actionBlend, upper: scene.actionUpper,
        weight: 1 - scene.actionBlend, pitch: scene.pitch, yaw: scene.twist,
        running: false, mapBank: assets.bank(scene.reaction))
    return !pose.hero.isEmpty && pose.hero.allSatisfy { simd_length($0) < 2048 }
}

// Jump, hold, drain, escape, getting up, defeat and restart in the real
// street. One JACK jumps at a time, and Harry walks again afterwards.
@Test(.needsDisc, arguments: CombatDifficulty.allCases)
func combatRomperEncounter(_ difficulty: CombatDifficulty) throws {
    var world = try romperPractice(difficulty)
    var baseline: [[Int]]?
    for hz in [120, 30] {
        world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: .rompers))
        var trace: [[Int]] = [], stages: [PlayerPin.Stage] = [], drains = 0, health = 100 * 4096
        var press = false
        for tick in 0..<(hz * 12) {
            // Both rates decide on the same 30 Hz grid.
            if tick.isMultiple(of: hz / 30) {
                press = world.combat?.injury.pin?.stage == .held && (tick * 10 / hz).isMultiple(of: 2)
            }
            world.advance(seconds: 1.0 / Double(hz), controls: press ? [.left] : [], running: false)
            let scene = try #require(world.combat)
            let first = try #require(scene.romper(0)), second = try #require(scene.romper(1))
            #expect(!(first.state.locked && second.state.locked))
            // CHARA_FILE_INFOS row 12. The camera stays on the street in a jump.
            #expect(first.cameraAnchor.lift == 3264 && first.cameraAnchor.floor != nil)
            if let pin = scene.injury.pin {
                if stages.last != pin.stage { stages.append(pin.stage) }
                #expect(scene.fullBody == pin.playback.pose && scene.reaction == .pinned && scene.phase == .lowered)
                if hz == 30 { #expect(posed(scene, in: world)) }
            }
            if scene.injury.health < health { drains += 1; health = scene.injury.health }
            guard (tick + 1).isMultiple(of: hz / 30) else { continue }

            trace.append(snapshot(world))
            if stages.contains(.rising) && scene.injury.pin == nil { break }
        }
        #expect(stages == [.landing, .held, .released, .rising] && drains > 0, "\(difficulty)")
        #expect(world.combat?.injury.pin == nil && world.combat?.injury.dead == false)

        let from = try #require(world.visiblePlayer).position
        for _ in 0..<(hz / 2) { world.advance(seconds: 1.0 / Double(hz), controls: [.backward], running: false) }
        #expect(simd_distance(from, try #require(world.visiblePlayer).position) > 0.2)
        if let baseline { #expect(trace == baseline, "\(difficulty)") } else { baseline = trace }
    }

    world.reset(combatRules: CombatRules(difficulty: difficulty, opponents: .rompers))
    #expect(world.combat?.hp == 100 && world.combat?.injury.pin == nil && world.combat?.status.enemies == 2)
    world.reset(combatRules: CombatRules())
    #expect(world.combat?.fullBody == nil && world.combat?.reaction == .torso)
}

// Without input the drain kills Harry, the hold outlives him and the scene
// stops on the game over that follows.
@Test(.needsDisc)
func combatRomperDeath() throws {
    var world = try romperPractice(.hard)
    var died: Int?, stopped: Int?
    for tick in 0..<(120 * 40) {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        let injury = try #require(world.combat).injury
        if injury.dead && died == nil { died = tick; #expect(injury.pin?.stage == .held) }
        if injury.pin?.expired(health: injury.health) == true { stopped = tick; break }
    }
    let wait = Double(try #require(stopped) - (try #require(died))) / 120
    #expect(abs(wait - 3.75) < 0.05, "\(wait)")
    let pose = world.combat?.fullBody
    world.advance(seconds: 0.1, controls: [.forward], running: false)
    #expect(world.combat?.fullBody == pose && world.combat?.hp == 0)
}

// Harry can die while one row of a hold still links to the next. The fall
// goes on from the pose and the weight that the link had, in the same bank.
@Test(.needsDisc, arguments: [PlayerPin.Hold.ground, .legs])
func combatHoldInterrupted(_ hold: PlayerPin.Hold) throws {
    var world = try romperPractice(.easy)
    let street = TownCollision(map: try TestDisc.map(.opening, loadStory: false))
    if hold == .ground {
        for tick in 0..<(120 * 12) {
            world.advance(
                seconds: 1.0 / 120, controls: (tick / 12).isMultiple(of: 2) ? [.left] : [], running: false)
            if let pin = world.combat?.injury.pin, pin.stage == .released, !pin.playback.active { break }
        }
    }

    var scene = try #require(world.combat), player = try #require(world.visiblePlayer)
    var clock = CombatClock()
    func advance(_ ticks: Int) {
        for _ in 0..<ticks {
            scene.tick(clock.next(raw: 34), player: &player, controls: [], running: false, collision: street)
        }
    }
    if hold == .legs {
        // Harry's side only. The slot belongs to a Romper that does nothing.
        scene.injury.grab(from: 0, .legs)
        advance(2)
    }
    let pin = try #require(scene.injury.pin), from = try #require(scene.actionFrom), blend = scene.actionBlend
    #expect(pin.hold == hold && !pin.playback.active && blend > 0 && scene.reaction == hold.bank)
    #expect(posed(scene, in: world))

    scene.injury.contact(500 * 4096, from: 0)
    advance(1)
    #expect(scene.injury.dead && scene.fall?.frame == 678 && scene.reaction == hold.bank)
    #expect(scene.actionFrom == from && scene.actionBlend > blend && scene.actionBlend < 1)
}

// Combat_AttackPerform answers an enemy by Harry's attackReceived. JACK's leap that touches nobody ends in the hold
// while Harry has not answered the attack of someone else.
@Test(.needsDisc)
func combatRomperCatchesStruckHarry() throws {
    let assets = try RomperAssets(TestDisc.library())
    let street = try combatStreet()

    func states(struck: Bool) -> Set<RomperControl.State> {
        var random = CombatRandom()
        var jack = Romper(at: [0, 0, 0], yaw: 0, difficulty: .normal, assets: assets, random: &random)
        var clock = CombatClock(), states = Set<RomperControl.State>()
        for _ in 0..<(120 * 12) {
            let view = RomperView(
                player: RomperTarget(point: [0, 0, 9000]), noise: 200, difficulty: .normal,
                canLeap: true, step: clock.next(raw: 34))
            _ = jack.advance(
                view, harry: .harry([50, 0, 50]), struck: struck, collision: street, others: [], random: &random)
            states.insert(jack.state.control)
        }
        return states
    }

    let missed = states(struck: false), caught = states(struck: true)
    #expect(missed.contains(.leap) && !missed.contains(.pin))
    #expect(caught.contains(.leap) && caught.contains(.pin))
}
