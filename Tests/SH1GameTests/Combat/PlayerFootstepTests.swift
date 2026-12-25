import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// Isolate the fatigue clock from the digital input and movement branches.
private extension PlayerLocomotion {
    mutating func advance(_ action: Motion, delta: Int, health: Int, phase: WeaponPhase) {
        guard delta > 0 else { return }
        let incoming = motion
        if action == .idle && phase == .lowered && exhaustion.tired(health: health) {
            select(.exhausted)
        } else if action != .idle || motion != .exhausted || resetIdle || phase != .lowered {
            select(action)
        }
        advance(from: incoming, to: motion, delta: delta, health: health, phase: phase)
    }
}

// ae9ba34 EUR player_control.c 469–478, 4706–4718, 5155, 5715,
// 5804, 6583–6622. The isolated lower-state branches use Q12 inputs.
// Active runs get the second increment. Crossing into or out of a run
// can change the state between those writes.
@Test func combatExhaustion() {
    typealias Effort = PlayerExhaustion.Effort
    let checks: [(Int, Bool, Effort, Bool, Int, Int)] = [
        (40959, false, .running, false, 1, 40959),
        (40959, true, .running, false, 1, 40960),
        (40959, true, .running, true, 1, 40961),
        (143357, true, .running, true, 1, 143359),
        (143358, true, .running, true, 1, 143360),
        (143359, true, .running, true, 1, 143360),
        (143360, true, .running, true, 164, 143360),
        (143360, true, .resting, false, 164, 143196),
        (143360, true, .moving, false, 164, 143360),
        (41000, false, .resting, false, 164, 40672),
        (41000, false, .moving, false, 164, 40836),
        (327, false, .resting, false, 164, 0),
        (328, false, .resting, false, 164, 0),
        (329, false, .resting, false, 164, 1),
    ]
    for (timer, incoming, effort, active, delta, expected) in checks {
        var fatigue = PlayerExhaustion(timer: timer)
        fatigue.update(delta: delta, wasRunning: incoming, effort: effort, activeRun: active)
        #expect(fatigue.timer == expected)
    }
    for hp in [122879, 122880, 122881] {
        for initial in [40959, 40960, 40961] {
            var legs = PlayerLocomotion(exhaustion: PlayerExhaustion(timer: initial))
            legs.advance(.idle, delta: 164, health: hp, phase: .lowered)
            #expect(legs.status == (hp < 122880 || initial >= 40960 ? 54 : 52))
            #expect(legs.exhaustion.timer == initial - 328)
        }
    }
    // 20 * 164 per link update. Step 2 enters the active row,
    // step 3 charges the first additional 164.
    for action: PlayerLocomotion.Motion in [.run, .runLeft, .runRight] {
        var legs = PlayerLocomotion()
        for (i, timer) in [0, 164, 492, 820, 1148].enumerated() {
            legs.advance(action, delta: 164, health: 409600, phase: .lowered)
            #expect(legs.exhaustion.timer == timer)
            #expect(legs.linking == (i == 0))
        }
        legs.advance(.idle, delta: 164, health: 409600, phase: .lowered)
        #expect(legs.exhaustion.timer == 984)
        legs.advance(.idle, delta: 164, health: 409600, phase: .aiming)
        #expect(legs.exhaustion.timer == 656)
        legs.advance(.idle, delta: 164, health: 409600, phase: .reload)
        #expect(legs.exhaustion.timer == 492)
    }
}

// Same isolated branches plus Anim_BlendLinear / Anim_PlayLoop with
// bones disabled, Q12 delta 164 per positive update, starting at key 503.
// Sound checks the incoming key. A crossed recovery threshold resets
// the two models for the following control update, not the current pose.
@Test func combatRecoveryLoop() {
    func replay(
        _ timer: Int, _ hp: Int, through end: Int, breaths: [Int],
        expected: [[Int]]
    ) {
        var legs = PlayerLocomotion(exhaustion: PlayerExhaustion(timer: timer))
        var heard = [Int]()
        var feet = PlayerFootsteps()
        var random = CombatRandom()
        for tick in 1...end {
            legs.advance(.idle, delta: 164, health: hp, phase: .lowered)
            if feet.advance(legs.contact, material: 1, random: &random).contains(where: { $0.cue == .breath }) {
                heard.append(tick)
            }
            if let row = expected.first(where: { $0[0] == tick }) {
                let state = [
                    tick, legs.exhaustion.timer, legs.status, legs.key, legs.alpha, legs.keyRate, legs.time & 4095,
                ]
                #expect(state == row)
            }
            let previous = legs.sample
            legs.advance(.idle, delta: 0, health: hp, phase: .lowered)
            #expect(legs.sample == previous)
        }
        #expect(heard == breaths)
    }
    replay(
        40960, 122880, through: 7, breaths: [],
        expected: [
            [1, 40632, 54, 503, 820, 20480, 0], [4, 39648, 54, 503, 3280, 20480, 0],
            [5, 39320, 55, 543, 0, 20480, 0], [6, 38992, 55, 543, 0, 36864, 1476], [7, 38664, 52, 543, 820, 20480, 0],
        ])
    replay(
        51201, 122880, through: 33, breaths: [25],
        expected: [
            [6, 49233, 55, 543, 0, 49152, 1968], [7, 48905, 55, 543, 0, 45056, 3772],
            [24, 43329, 55, 551, 0, 40960, 688], [31, 41033, 55, 553, 0, 40960, 3976],
            [32, 40705, 55, 554, 0, 36864, 1356], [33, 40377, 52, 554, 820, 20480, 0],
        ])
    replay(
        143360, 122880, through: 32, breaths: [12, 31],
        expected: [
            [11, 139752, 55, 551, 0, 139264, 688], [12, 139424, 55, 552, 0, 139264, 2168],
            [13, 139096, 55, 553, 0, 135168, 3484], [25, 135160, 55, 544, 0, 131072, 2728],
            [31, 133192, 55, 552, 0, 131072, 1448],
        ])
    replay(
        0, 122879, through: 27, breaths: [26],
        expected: [
            [6, 0, 55, 543, 0, 40961, 1640], [25, 0, 55, 551, 0, 40961, 32], [26, 0, 55, 551, 0, 40961, 1672],
        ])
}

@Test func combatHeavyBreath() throws {
    // A hit leaves 29 HP and no exhaustion. After the recoil link,
    // the original breath at 551 uses SfxFlag_NoDistAtten and clears noise.
    var f = RangeFixture(distance: 30)
    f.scene.injury.contact(71 * 2048, from: 0)
    var sounds = [CombatSound]()
    for _ in 0..<240 {
        f.advance(1)
        if let sound = f.scene.sounds.first(where: { $0.sample == .cue(.breath) }) {
            #expect(f.scene.noise == 0 && f.player.locomotion?.status == 55)
            sounds.append(sound)
        }
    }
    #expect(f.scene.hp == 29)
    #expect(f.player.locomotion?.keyRate == 11 * 4096)
    #expect(sounds.count == 1)
    let breath = try #require(sounds.first)
    #expect(breath.sample.id == 1320 && breath.gain == 64 && breath.mix.volume == 64)
    let distant = CombatSound(
        .cue(.breath), at: .zero, volume: 64, player: .zero,
        camera: CameraPose(position: [0, 0, 30], yaw: 0, pitch: 0))
    #expect(distant.mix.volume == 64 && distant.sample.trim == -40)
}

// EUR ae9ba34, isolated Player_FootstepSfxGet, Player_FootstepSfxPlay,
// func_8007B924 and func_80071620. MAP0_S00, seed 1514, no audio output.
// Positive updates halve field_10C before each injected control frame.
// The wall type is a separate input from the floor under Harry.
@Test func combatMaterialContacts() {
    var random = CombatRandom()
    var feet = PlayerFootsteps()
    var heard = [[Int]]()
    var noise: UInt8 = 0
    var decay = [Int]()
    func play(
        _ motion: PlayerLocomotion.Motion, _ keys: ClosedRange<Int>, wall: Int = 0,
        floor: (Int) -> Int
    ) {
        for k in keys {
            let frame = PlayerFootsteps.Frame(motion: motion, status: 2 * motion.rawValue + 1, key: k)
            noise >>= 1
            for event in feet.advance(frame, material: floor(k), wall: wall, random: &random) {
                noise = event.noise
                heard.append([k, event.cue.rawValue, event.pitch ?? 999, event.gain, Int(noise)])
            }
            if motion == .turnRight { decay.append(Int(noise)) }
        }
    }
    play(.turnRight, 199...205) { _ in 1 }
    play(.walk, 1...8) { $0 < 6 ? 1 : 3 }
    play(.walk, 16...19) { _ in 6 }
    play(.wallLeft, 160...168) { _ in 1 }
    play(.stumble, 170...178, wall: 10) { _ in 10 }
    play(.stumbleLeft, 337...349, wall: 3) { _ in 3 }
    #expect(decay == [0, 242, 121, 60, 30, 241, 120])
    #expect(
        heard == [
            [200, 1311, -14, 24, 242], [204, 1311, -15, 24, 241], [6, 1312, 4, 64, 20], [18, 1332, 1, 64, 17],
            [161, 1311, 38, 128, 102], [164, 1311, 77, 128, 141], [166, 1311, 49, 128, 113],
            [171, 1332, 61, 128, 125], [173, 1333, 999, 128, 64], [174, 1332, 62, 128, 126], [176, 1332, 63, 128, 127],
            [340, 1314, 999, 128, 64], [341, 1312, 6, 64, 22], [343, 1312, 14, 64, 30], [346, 1312, 44, 128, 108],
        ])
    #expect(noise == 13 && feet.runStepCount == 0)
    #expect(
        [0, 1, 2, 3, 4, 6, 7, 8, 9, 10, 11].map { PlayerFootsteps.sound(on: $0).rawValue }
            == [1311, 1311, 1389, 1312, 1313, 1332, 1311, 1330, 1331, 1332, 1332])
    #expect(PlayerFootsteps.sound(on: 9, in: .townHouses) == .houseFloor9)
    #expect(PlayerFootsteps.sound(on: 8, in: .town, at: [100, 30]) == .floor2)
    #expect(PlayerFootsteps.sound(on: 8, in: .town, at: [100, -30]) == .floor8)
    for material in [1, 10] {
        var other = PlayerFootsteps()
        // Crossing 173 and 174 together emits the step before the impact.
        let hit = other.advance(
            .init(motion: .stumble, status: 23, key: 174),
            material: material, wall: 11 - material, random: &random)
        #expect(hit.map { $0.cue } == (material == 1 ? [.concrete, .stumbleMetal] : [.metal, .stumble]))
        #expect(hit.last?.noise == 64)
    }
}

// Same source, every key of three forward loops, then
// Player_MovementStateReset and two active idle updates.
@Test func combatRunContacts() {
    var random = CombatRandom()
    var feet = PlayerFootsteps()
    var events = [[Int]]()
    for _ in 0..<3 {
        for k in 26...45 {
            let frame = PlayerFootsteps.Frame(motion: .run, status: 7, key: k)
            for event in feet.advance(frame, material: 8, random: &random) {
                #expect(event.cue == .floor8 && event.gain == 128)
                events.append([k, event.pitch ?? -1, Int(event.noise), feet.runStepCount])
            }
        }
    }
    #expect(
        events == [
            [31, 39, 103, 1], [41, 44, 108, 2], [31, 49, 113, 3], [41, 79, 143, 4], [31, 50, 114, 5], [41, 42, 106, 6],
        ])
    let link = PlayerFootsteps.Frame(motion: .idle, status: 52, key: 45)
    let idle = PlayerFootsteps.Frame(motion: .idle, status: 53, key: 503)
    #expect(feet.advance(link, material: 4, random: &random).isEmpty)
    #expect(feet.runStepCount == 0)
    #expect(feet.advance(idle, material: 4, random: &random) == [.init(.floor4, 24, -7, 9)])
    #expect(feet.advance(idle, material: 4, random: &random).isEmpty)
}

// EUR ae9ba34 Player_LowerBodyMoveStateGet, injected Ray_GeomTraceGet
// contacts in Q12. First height and material win. The angle comparison
// is unsigned after averaging the signed normals, without wrapping again.
@Test func combatWallProbe() throws {
    var wall = PlayerWall()
    func classify(_ normal: Int, _ height: Int, _ material: Int = 10) -> PlayerWall.Obstacle {
        let a = PlayerWall.Contact(distance: 1792, height: height, material: material, normalYaw: normal)
        let b = PlayerWall.Contact(distance: 2032, height: -300, material: 1, normalYaw: normal)
        return wall.classify(a, b, y: 0, heading: 0)
    }
    for normal in [1820, 1821, 2048, 2274, 2275] {
        let valid = normal > 1820 && normal < 2275
        for height in [-5325, -5324, -5323, -1229, -1228, -1227] {
            let expected: PlayerWall.Obstacle = valid && height <= -1228 ? (height <= -5324 ? .high : .low) : .clear
            #expect(classify(normal, height) == expected)
            #expect(wall.distance == 1912 && wall.material == 10)
        }
    }
    #expect(classify(-2048, -6000, 0) == .low)
    #expect(classify(-2048, -6000, 12) == .low)
    #expect(classify(-2048, -6000) == .high)

    // At 0 speed the two casts start at X ±819 and Y −1638, reaching
    // Z 3072. A hit on just the right side must not replace the record.
    let half = StreetBarrier(start: [0, -0.5], end: [2, -0.5], radius: 0, height: 2)
    let partial = try combatStreet(walls: [half])
    #expect(wall.probe(at: .zero, heading: 0, speed: 0, in: partial) == .clear)
    #expect(wall.distance == 1912 && wall.material == 10)
    for (z, h, speed, expected): (Float, Float, Int, PlayerWall.Obstacle) in [
        (0.5, 2, 0, .high), (0.5, 0.5, 0, .clear), (0.5, 1, 0, .low), (1, 2, 0, .clear), (1, 2, 8777, .high),
    ] {
        let edge = StreetBarrier(start: [-2, -z], end: [2, -z], radius: 0, height: h)
        let street = try combatStreet(walls: [edge])
        #expect(wall.probe(at: .zero, heading: 0, speed: speed, in: street) == expected)
        if expected != .clear { #expect(wall.distance == Int(z * 4096) && wall.material == 1) }
    }
}
