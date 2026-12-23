import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func airPractice() throws -> World {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    return try World(map: disc.map(.opening, loadStory: false), combatAssets: CombatAssets(disc))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirSlots() throws {
    // All consumers use the NPC index even if an actor has zero HP.
    var world = try airPractice()
    let pair = try #require(world.combat)
    #expect(pair.status.enemies == 2 && pair.dogs.count == 2)
    #expect(pair.rules.opponents == .groaners)
    let pairPositions = pair.dogs.map(\.position)
    world.reset(combatRules: CombatRules(opponents: .glide))
    let snapshot = world
    let player = try #require(world.presentation.player)
    var scene = try #require(world.combat)
    let bird = try #require(scene.bird)
    let start = bird.positionQ12
    #expect(scene.enemies.count == 1 && scene.dogs.isEmpty)
    let camera = try #require(scene.cameraSubject(player, turnRate: 0, elapsed: 0).enemy)
    #expect(camera.slot == 0 && camera.height == 6553 && camera.distance == 12288)
    world.combatKey(.aim, down: true)
    world.advance(seconds: 1.0 / 30, controls: [], running: false)
    #expect(world.combat?.target == 0)
    #expect(world.combat?.bird?.positionQ12 != start)
    #expect(snapshot.combat?.target == nil && snapshot.combat?.bird?.positionQ12 == start)
    world.reset()
    #expect(world.combat?.status == snapshot.combat?.status)
    #expect(world.combat?.bird?.positionQ12 == start)
    world.reset(combatRules: CombatRules())
    #expect(world.combat?.dogs.map(\.position) == pairPositions)
    #expect(world.combat?.bird == nil)
    #expect(snapshot.combat?.bird?.control.rawValue == 38)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirStreet() throws {
    // Exercise weapon_data.c 40–42 through World on the same street at
    // both render rates. Compare common presentation instants, including RNG.
    var world = try airPractice()
    for (preset, kind) in [(CombatOpponents.ground, AirAttack.standBite), (.hover, .hoverBite), (.glide, .scratch)] {
        var baseline: [[Int]]?
        for rate in [120, 30] {
            world.reset(combatRules: CombatRules(opponents: preset))
            let start = try #require(world.combat?.bird?.positionQ12)
            var trace: [[Int]] = []
            var hit = false, engaged = false
            for i in 1...rate * 2 {
                world.advance(seconds: 1.0 / Double(rate), controls: [], running: false)
                guard let scene = world.combat, let bird = scene.bird else {
                    Issue.record("Lost practice slot")
                    return
                }
                let status = scene.status
                hit = hit || status.hurt
                engaged = engaged || bird.attack == kind
                if i.isMultiple(of: rate / 30) {
                    let p = bird.positionQ12
                    trace.append([
                        p.x, p.y, p.z, bird.yaw, bird.clock.key, bird.clock.time, bird.control.rawValue, bird.step,
                        scene.injury.health, scene.injury.pending, Int(scene.random.seed),
                    ])
                }
            }
            if let baseline { #expect(trace == baseline) } else { baseline = trace }
            let scene = try #require(world.combat)
            #expect(engaged && hit && scene.bird?.positionQ12 != start)
            #expect(scene.status.rules.opponents == preset && scene.status.enemies == 1)
            #expect(scene.hp < 100 && !world.inCutscene)
            world.reset()
            #expect(world.combat?.bird?.positionQ12 == start)
            #expect(world.combat?.status.hp == 100)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirInjury() throws {
    // Combat_HitApply followed on the next player update by Player_ReceiveDamage.
    // The opening doubles the randomized amount on all three difficulties.
    var world = try airPractice()
    for (preset, id, base, sound) in [
        (CombatOpponents.ground, 40, 22, 1329), (.hover, 41, 18, 1329), (.glide, 42, 10, 1327),
    ] {
        world.reset(combatRules: CombatRules(opponents: preset))
        world.combatKey(.aim, down: true)
        var pending = 0, delivered = 0
        for _ in 0..<220 {
            world.advance(seconds: 1.0 / 120, controls: [], running: false)
            guard let s = world.combat, let b = s.bird else {
                Issue.record("Missing Air Screamer")
                return
            }
            if pending > 0 {
                #expect(s.injury.pending == 0 && s.injury.attacker == nil)
                #expect(s.injury.health == 409600 - pending * 2)
                let expected = id == 40 ? 718...732 : 801...815
                #expect(s.injury.animation?.clip.keys == expected)
                #expect(s.injury.headReaction == (id != 40))
                #expect(s.sounds.map { $0.sample.id }.contains(sound))
                #expect(s.target == nil && s.reacting && s.phase == .lowered)
                delivered += 1
                pending = 0
            } else if s.injury.pending > 0 {
                #expect(b.attack?.rawValue == id && b.strike.hit)
                #expect(s.injury.attacker == 0 && s.hp == 100)
                #expect(s.injury.pending % base == 0 && (3584...4608).contains(s.injury.pending / base))
                #expect(s.target == 0 && !s.reacting)
                pending = s.injury.pending
            }
        }
        #expect(delivered == 1 && pending == 0)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirWeapons() throws {
    // Ranged attacks use the current 3D hull. A pipe strike while
    // facing the hovered target selects the separate rear reaction.
    var world = try airPractice()
    for (preset, weapon, reaction) in [
        (CombatOpponents.ground, Weapon.handgun, 16), (.hover, .pipe, 30),
        (.hover, .rifle, 32), (.glide, .rifle, 45),
    ] {
        world.reset(combatRules: CombatRules(opponents: preset))
        let initial = try #require(world.combat?.bird?.healthQ12)
        world.combatKey(.select(weapon), down: true)
        world.combatKey(.aim, down: true)
        var connected = false, knockdown = false, injured = false, retired = false
        for t in 0..<540 {
            if t >= 60 && (t - 60) % 40 == 0 { world.combatKey(.attack, down: true) }
            if t >= 60 && (t - 60) % 40 == 13 { world.combatKey(.attack, down: false) }
            world.advance(seconds: 1.0 / 120, controls: [], running: false)
            guard let scene = world.combat, let bird = scene.bird else {
                Issue.record("Missing slot")
                return
            }
            if bird.control.rawValue == reaction && scene.status.hit && bird.healthQ12 < initial { connected = true }
            if bird.control.rawValue == 31 { injured = true }
            if bird.control.rawValue == 2 && bird.positionQ12.y >= -128 { knockdown = true }
            if bird.healthQ12 < 0 && scene.target == nil && scene.status.enemies == 0 { retired = true }
        }
        #expect(connected)
        if weapon == .pipe { #expect(injured) } else { #expect(knockdown && retired) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirDeath() throws {
    // No input. One attack may not queue damage twice during a single
    // animation, even if Harry stays in the volume until the last key.
    var world = try airPractice()
    world.reset(combatRules: CombatRules(opponents: .ground))
    var contacts = 0, pending = 0, expected = 409600
    for _ in 0..<(120 * 40) {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
        guard let s = world.combat, let bird = s.bird else {
            Issue.record("Lost actor")
            return
        }
        if pending > 0 {
            expected -= pending * 2
            #expect(s.injury.health == (expected < 0 ? -1 : expected))
            #expect(s.injury.pending == 0)
            pending = 0
        }
        if s.injury.dead {
            #expect(s.status.hp == 0 && s.fall != nil)
            #expect(s.injury.animation?.clip.keys == 678...713)
            break
        }
        if s.injury.protection != nil {
            #expect(bird.attack == nil)
            #expect(s.injury.pending == 0)
        }
        if s.injury.pending > 0 {
            #expect(bird.strike.hit)
            pending = s.injury.pending
            contacts += 1
        }
    }
    #expect(contacts >= 3 && world.combat?.injury.dead == true)
    world.reset()
    #expect(world.combat?.hp == 100 && world.combat?.injury.protection == nil)
    #expect(world.combat?.bird?.control.rawValue == 10)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirVoice() throws {
    // EUR sharedFunc_800D2274 and 800D2390 compiled together with the
    // PAL 524 flags, a flat floor and the event schedule below. Hash order
    // is cue ID then volume, or just the ID for Sd_SfxStop.
    var world = try airPractice()
    let frames = try #require(world.combatAssets?.airFrames)
    let bank = frames.sounds
    #expect(bank.map { $0.cue.rawValue } == [1313, 1316, 1376, 1377, 1378, 1379, 1380, 1381, 1382, 1383, 1316])
    #expect(bank.map(\.volume) == [128, 128, 128, 196, 128, 128, 196, 128, 128, 128, 196])
    let runs: [(Int, Int, Int, UInt32, UInt32)] = [
        (1, 0, 37, 0x13845c09, 0x48109800), (2, 819, 44, 0xb2851b88, 0x413be200),
        (7, 0, 33, 0xe0b85849, 0x96662000), (0, 0, 33, 0xe0b85849, 0x96662000),
        (12, 1200, 33, 0xe0b85849, 0x96662000), (1, 510, 48, 0x7aa1aec8, 0xf2e65a00),
    ]
    for (material, altitude, count, output, latches) in runs {
        var voice = AirVoice()
        var sounds: UInt32 = 0, pending: UInt32 = 0
        var played = 0, stops = 0
        for key in 0..<524 {
            if [21, 310, 405].contains(key) { voice.attack() }
            if key == 4 || key == 14 { voice.strike(.standBite) }
            if key == 39 { voice.strike(.scratch) }
            if key == 66 || key == 100 || key == 499 { voice.hurt(dead: false) }
            if key == 495 { voice.hurt(dead: true) }
            if key == 496 { voice.cry() }
            voice.emit(bank, health: key < 495 ? 1 : 0) { sample, volume in
                sounds = sounds &* 31 &+ UInt32(sample.id)
                if case .stop(let cue) = sample {
                    #expect(key == 495 && cue == .airCry)
                    stops += 1
                } else {
                    sounds = sounds &* 31 &+ UInt32(volume)
                    played += 1
                }
            }
            voice.sample(frames[key], altitude: altitude, material: material)
            pending = pending &* 31 &+ UInt32(voice.pending)
        }
        #expect(stops == 1 && played == count)
        #expect(sounds == output && pending == latches)
    }
    // Six metres to the right, camera at Harry, full attenuation factor.
    // 1383 has -30 trim and no explicit pitch. Vc_StereoBalanceGet saturates at 127.
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    let event = CombatSound(.cue(.airTransition), at: [6, 0, 0], volume: 128, player: .zero, camera: camera)
    #expect(event.mix.volume == 128 && event.mix.balance == 127 && event.mix.fine == 0)
    #expect(event.mix.left == 1 && event.mix.right == 49)

    for preset in [CombatOpponents.ground, .hover, .glide] {
        world.reset(combatRules: CombatRules(opponents: preset))
        var previous: SIMD3<Float>?
        var order: [Int] = []
        for _ in 0..<200 {
            let at = world.combat?.bird?.position
            world.advance(seconds: 1.0 / 120, controls: [], running: false)
            guard let s = world.combat else { break }
            let events = s.sounds
            for event in events where event.sample == .cue(.airAttack) {
                #expect(event.position == at && event.gain == 128)
                order.append(event.sample.id)
            }
            if previous != nil {
                let hurt = preset == .glide ? 1327 : 1329
                let effect = preset == .glide ? 1316 : 1313
                let pair = events.filter { $0.sample.id == hurt || $0.sample.id == effect }
                #expect(pair.map { $0.sample.id } == [hurt, effect])
                #expect(pair.last?.position == previous)
                order += pair.map { $0.sample.id }
                break
            }
            if s.injury.pending > 0 { previous = s.bird?.position }
        }
        #expect(order == (preset == .glide ? [1379, 1327, 1316] : [1379, 1329, 1313]))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirNavigation() throws {
    // EUR ae9ba34 air_screamer.c. C controls and their original target
    // and probability helpers, type 0, slot 0, 427 HP, threat 0.5,
    // flat open ground. Stubbed LOS clear, height and launch permitted,
    // no damage, drops, steering feedback or sound. For each of 12,768
    // inputs fold the resulting control, step, timer, draw count, raw
    // animation status and target XYZ in that order. Keep the hashes
    // separate by control to isolate discrepancies in the state graph.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    var field = AirField(
        player: [0, 0, 20480], yaw: 2048, collision: try combatStreet(), ceilings: AirCeilings([], around: .zero))
    let references: [(control: Int, last: Int, expected: UInt32)] = [
        (4, 6, 0xe7edd7b0),
        (18, 6, 0x294d1ce8),
        (33, 5, 0xfa7dca0b),
        (6, 7, 0xc4776e4e),
        (7, 7, 0x07a9ca48),
        (20, 7, 0x3358127c),
        (21, 7, 0x9fa62140),
        (35, 11, 0x2c6faf7c),
        (36, 11, 0x19c74d94),
        (8, 5, 0x458f3a3c),
        (22, 5, 0x335d9360),
        (37, 6, 0x411b6250),
        (13, 4, 0x551cf9ce),
        (26, 4, 0x4802a710),
        (41, 6, 0xccb37420),
        (14, 5, 0x6bafc630),
        (27, 5, 0x3e9602f0),
        (42, 5, 0x65967ad0),
        (15, 0, 0x74e160e0),
        (28, 0, 0x093d3b98),
        (43, 0, 0x28a40378),
    ]
    for (control, last, expected) in references {
        let kind: AirAttack = control < 18 ? .standBite : (control < 33 ? .hoverBite : .scratch)
        var rng = CombatRandom()
        let p: SIMD3<Int> = [0, kind == .standBite ? 0 : -6553, 0]
        var base = AirScreamer(kind, at: p, yaw: 0, field: field, assets: assets, random: &rng)
        base.control = try #require(AirControl(rawValue: control))
        base.sense.threat = 2048
        base.sense.distance = 20480
        var check: UInt32 = 0
        for (timer, distance, mode) in [(0, 20480, 2), (5120, 1024, 2), (8000, 24576, 5)] {
            base.timer = timer
            base.target.z = distance
            base.mode = mode
            base.alert = mode == 5
            for step in 0...last {
                for flags in 0..<8 {
                    base.sense.audible = flags & 1 != 0
                    base.sense.nearby = flags & 2 != 0
                    base.sense.visible = flags & 4 != 0
                    field.noise = base.sense.audible ? 4 : 0
                    for seed: UInt32 in [1514, 2, 0, 4579] {
                        var actor = base
                        actor.step = step
                        var random = CombatRandom(seed: seed, recording: true)
                        _ = actor.decide(field, delta: 163, random: &random)
                        let status = Int(actor.clock.motion.rawValue) * 2 + (actor.clock.active ? 1 : 0)
                        let t = actor.target
                        for v in [
                            actor.control.rawValue, actor.step, actor.timer, random.draws?.count ?? -1, status, t.x,
                            t.y, t.z,
                        ] {
                            check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
                        }
                    }
                }
            }
        }
        #expect(check == expected, "Air Screamer control \(control)")
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirDetour() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let wall = StreetBarrier(start: [-0.8, -2.5], end: [0.8, -2.5], radius: 0, height: 3)
    let field = AirField(
        player: [0, 0, 20480], yaw: 2048, collision: try combatStreet(walls: [wall]),
        ceilings: AirCeilings([], around: .zero))
    for kind in AirAttack.allCases {
        let start: SIMD3<Int> = [0, kind == .standBite ? 0 : -6553, 0]
        var setup = CombatRandom()
        let base = AirScreamer(kind, at: start, yaw: 0, field: field, assets: assets, random: &setup)
        for rate in [25, 120] {
            var bird = base
            var random = CombatRandom(seed: 1514)
            var crossed = false, reacquired = false, hit = false
            for tick in 0..<(rate * 15) {
                let previous = bird.positionQ12
                let delta = (tick + 1) * 4096 / rate - tick * 4096 / rate
                let contact = bird.advance(field, delta: delta, random: &random)
                if tick == 0 {
                    #expect(!bird.sense.visible)
                    #expect(bird.control.rawValue == kind.control.rawValue + 1)
                    // 800D4E84. Tied lanes at ±22.5°, choose the first
                    // in the nine-ray scan. The obstacle blocks the centre.
                    #expect(bird.waypoint.x == -1567 * 8)
                    #expect(bird.waypoint.z == 3784 * 8)
                }
                if previous.z < 10240 && bird.positionQ12.z >= 10240 {
                    #expect(abs(bird.positionQ12.x) > 3277)
                    crossed = true
                }
                if bird.sense.visible && [10, 23, 38].contains(bird.control.rawValue) { reacquired = true }
                if contact != nil {
                    #expect(crossed && reacquired)
                    hit = true
                    break
                }
            }
            #expect(hit)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirSignals() throws {
    // EUR 800D3758 records the old bearing/distance before proximity
    // and sound move the remembered head. A successful ray wins over both.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let wall = StreetBarrier(start: [-3, -2.5], end: [3, -2.5], radius: 0, height: 3)
    let ceilings = AirCeilings([], around: .zero)
    let hidden = AirField(player: [0, 0, 20480], collision: try combatStreet(walls: [wall]), ceilings: ceilings)
    var visible = AirField(player: hidden.player, collision: try combatStreet(), ceilings: ceilings)
    visible.noise = 30
    var random = CombatRandom()
    for kind in AirAttack.allCases {
        let start: SIMD3<Int> = [0, kind == .standBite ? 0 : -6553, 0]
        var base = AirScreamer(kind, at: start, yaw: 0, field: hidden, assets: assets, random: &random)
        base.sense.head = [24576, -6553, 0]
        base.hasDetectedPlayer = false
        base.change(kind.watch)
        base.step = 2
        // At five metres and Normal difficulty, hearing requires a
        // signal of 4/3.5 (walking) or 3.5/2.5 (airborne) in Q4.
        let threshold = kind == .standBite ? 19 : 23
        for strength in [threshold - 1, threshold, threshold + 1] {
            var field = hidden
            field.noise = strength
            var bird = base
            _ = bird.advance(field, delta: 163, random: &random)
            #expect(!bird.sense.visible && !bird.sense.nearby)
            #expect(bird.sense.distance == 24576 && bird.sense.bearing == 1024)
            #expect(bird.sense.audible == (strength >= threshold))
            let head: SIMD3<Int> = strength < threshold ? base.sense.head : [0, -4505, strength << 8]
            #expect(bird.sense.head == head)
            #expect(bird.control == kind.watch)
            #expect(bird.step == (strength >= threshold ? 3 : 2))
            #expect(!bird.hasDetectedPlayer)
        }
        // Seeing the player transitions through investigation. The
        // awareness bit is only set on entry to evaluation.
        for next in [kind.investigate, kind.evaluate] {
            _ = base.advance(visible, delta: 163, random: &random)
            #expect(base.sense.visible && base.sense.audible)
            #expect(base.sense.head == [0, -6553, 20480])
            #expect(base.control == next)
            #expect(!base.hasDetectedPlayer)
        }
        _ = base.advance(visible, delta: 163, random: &random)
        #expect(base.hasDetectedPlayer)
        base.change(kind.disengage)
        _ = base.decide(hidden, delta: 163, random: &random)
        #expect(!base.hasDetectedPlayer)
        #expect(base.control == kind.patrol && base.step == 0)
    }
}
