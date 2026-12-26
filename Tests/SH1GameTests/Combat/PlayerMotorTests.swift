import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// EUR ae9ba34, player_control.c 4663–4717, 4984–4995, 5322–5357,
// 1248–1279. At delta 164, run starts at 26 on update 3 and reaches
// 30 / 41 on 7 / 16. The 10/s link takes three updates, then idle
// blends at 5/s for five. Keep this independent of display timing.
@Test func combatRunRelease() throws {
    let street = try combatStreet()
    for (lastForward, lastShift, destination) in [(6, 40, 8), (15, 15, 20), (17, 15, 20)] {
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: 0, collision: street)
        let link = destination == 8 ? 8 : 17
        for tick in 1...40 {
            player.updateCombat(
                CombatStep(vCount: 634), controls: tick <= lastForward ? [.forward] : [],
                running: tick <= lastShift, stance: .init(weapon: .blaster),
                health: 69 * 4096, contacts: 0, actors: [], collision: street)
            let motor = try #require(player.motor)
            let legs = motor.legs
            switch tick - link {
            case -1:
                #expect(legs.status == 7 && legs.key == (destination == 8 ? 30 : 41))
            case 0:
                #expect(motor.state == .walk && legs.gaitKey == destination)
            case 1:
                #expect(motor.state == .idle && legs.changingGait)
            case 2:
                #expect(legs.status == 5 && legs.key == destination)
            case 3:
                #expect(legs.status == 52 && legs.key == destination && legs.alpha == 820)
            case 7, 8, 40 - link:
                #expect(player.speed == 0 && player.action == .idle)
                #expect(legs.status == 53 && motor.torso.status == 53)
            default: break
            }
        }
    }
}

// EUR ae9ba34. Isolated player_control.c 647–731, 2520–2689,
// 3259–3595, 4553–6317, 6568–7009 and digital Player_Controller,
// Anim_BlendLinear / PlayLoop / PlayOnce without bones. Stationary
// active idle 53 at key 503, Normal MAP0_S00, vCount 634 (164 / 1612).
// The flat collision stub passes each offset through before Y clamping.
// Host rounded sin/cos and truncated roots. Columns in native Q12 are
// update, status, key, blend, yaw, heading, requested and adjusted speed,
// XYZ, run distance, step count and SFX. No display interpolation.
@Test func combatMotorTraces() throws {
    var street = try combatStreet()
    func replay(_ keys: (Int) -> Int, _ rows: [[Int]], lines: Int = 634, line: SourceLocation = #_sourceLocation) {
        for weapon in Weapon.allCases {
            var player = TownPlayer(collision: street)
            player.place(at: .zero, facing: 0, collision: street)
            var feet = PlayerFootsteps()
            var random = CombatRandom()
            for tick in 1...(rows.last?[0] ?? 1) {
                let mask = keys(tick)
                let input = motorControls(mask)
                let grounded = player.grounded
                player.updateCombat(
                    CombatStep(vCount: lines), controls: input, running: mask & 64 != 0,
                    stance: .init(weapon: weapon), health: 409600, contacts: feet.runStepCount,
                    actors: [], collision: street)
                guard let motor = player.motor else {
                    Issue.record("Missing movement state")
                    return
                }
                if motor.skipFirstContact { feet.skipFirstContact() }
                let events = feet.advance(motor.legs.contact, material: 1, grounded: grounded, random: &random)
                if let row = rows.first(where: { $0[0] == tick }) {
                    let p = player.position
                    let actual = [
                        tick, motor.legs.status, motor.legs.key, motor.legs.alpha, motor.yaw, motor.heading,
                        motor.speed, GroanerMovement.q(player.speed), GroanerMovement.q(p.x),
                        GroanerMovement.q(-p.y), GroanerMovement.q(-p.z), motor.runDistance,
                        feet.runStepCount, events.last?.cue.rawValue ?? 0,
                    ]
                    #expect(actual == row, sourceLocation: line)
                }
            }
        }
    }
    // Walk, run, walk and release.
    replay(
        { $0 < 6 ? 1 : ($0 <= 33 ? 65 : ($0 <= 45 ? 1 : 0)) },
        [
            [1, 53, 503, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            [2, 5, 1, 0, 0, 0, 1975, 1974, 0, 0, 79, 0, 0, 0],
            [3, 5, 1, 0, 0, 0, 1975, 1974, 0, 0, 158, 0, 0, 0],
            [4, 5, 2, 0, 0, 0, 1975, 1974, 0, 0, 237, 0, 0, 0],
            [9, 5, 7, 0, 0, 0, 5734, 5724, 0, 0, 1311, 0, 0, 1311],
            [13, 5, 10, 0, 0, 0, 5734, 5724, 0, 0, 2227, 0, 0, 0],
            [14, 0, 10, 1640, 0, 0, 5734, 5724, 0, 0, 2456, 237, 0, 0],
            [15, 0, 10, 3280, 0, 0, 9438, 9384, 0, 0, 2831, 616, 0, 0],
            [16, 7, 36, 0, 0, 0, 13142, 13112, 0, 0, 3355, 1143, 0, 0],
            [17, 7, 37, 0, 0, 0, 16384, 16384, 0, 0, 4011, 1801, 0, 0],
            [22, 7, 43, 0, 0, 0, 16384, 16384, 0, 0, 7291, 5091, 1, 1311],
            [23, 7, 44, 0, 0, 0, 16384, 16384, 0, -141, 7947, 5759, 1, 0],
            [30, 7, 32, 0, 0, 0, 16384, 16384, 0, 0, 12539, 10388, 2, 1311],
            [37, 7, 41, 0, 0, 0, 16384, 16384, 0, 0, 17131, 14994, 2, 0],
            [38, 0, 41, 1640, 0, 0, 16384, 16384, 0, 0, 17787, 0, 0, 0],
            [39, 0, 41, 3280, 0, 0, 12434, 12414, 0, 0, 18284, 0, 0, 0],
            [40, 5, 20, 0, 0, 0, 8484, 8444, 0, 0, 18622, 0, 0, 0],
            [41, 5, 20, 0, 0, 0, 5734, 5724, 0, 0, 18851, 0, 0, 1311],
            [46, 5, 2, 0, 0, 0, 5734, 5724, 0, 0, 19996, 0, 0, 0],
            [47, 5, 3, 0, 0, 0, 1784, 1782, 0, 0, 20067, 0, 0, 0],
            [48, 52, 3, 820, 0, 0, 0, 0, 0, 0, 20067, 0, 0, 0],
            [53, 53, 503, 0, 0, 0, 0, 0, 0, 0, 20067, 0, 0, 1311],
        ])
    // After six steps the right leg brakes from key 43.
    replay(
        { $0 <= 47 ? 65 : 0 },
        [
            [3, 7, 26, 0, 0, 0, 7408, 7401, 0, 0, 444, 525, 0, 0],
            [10, 7, 34, 0, 0, 0, 15021, 15014, 0, -141, 4464, 4569, 1, 0],
            [42, 7, 32, 0, 0, 0, 16333, 16318, 0, 0, 24540, 24781, 5, 1311],
            [50, 7, 42, 0, 0, 0, 16384, 16384, 0, 0, 29786, 30042, 6, 1311],
            [51, 7, 43, 0, 0, 0, 16384, 16384, 0, 0, 30442, 30700, 6, 0],
            [52, 7, 44, 0, 0, 0, 16384, 16384, 0, -141, 31098, 0, 0, 0],
            [53, 19, 150, 0, 0, 0, 15397, 15394, 0, -217, 31714, 0, 0, 0],
            [56, 19, 151, 0, 0, 0, 12436, 12414, 0, -59, 33323, 0, 0, 1311],
            [61, 19, 154, 0, 0, 0, 7501, 7489, 0, 0, 35213, 0, 0, 1311],
            [64, 19, 156, 0, 0, 0, 4540, 4521, 0, 0, 35874, 0, 0, 1311],
            [68, 19, 159, 0, 0, 0, 592, 590, 0, 0, 36204, 0, 0, 0],
            [69, 52, 159, 820, 0, 0, 0, 0, 0, 0, 36204, 0, 0, 0],
            [73, 53, 503, 0, 0, 0, 0, 0, 0, 0, 36204, 0, 0, 0],
        ])
    // Sidestep left while steering left.
    replay(
        { $0 <= 19 ? 20 : 0 },
        [
            [1, 53, 503, 0, 4024, 4024, 0, 0, 0, 0, 0, 0, 0, 0],
            [2, 11, 70, 0, 3993, 2969, 0, 0, 0, 0, 0, 0, 0, 0],
            [7, 11, 76, 0, 3838, 2814, 0, 0, 0, 0, 0, 0, 0, 0],
            [9, 11, 78, 0, 3776, 2752, 3950, 3949, -212, 0, -109, 0, 0, 0],
            [14, 11, 84, 0, 3621, 2597, 5120, 5094, -1036, 0, -716, 0, 0, 1311],
            [19, 11, 90, 0, 3466, 2442, 1170, 1166, -1558, 0, -1306, 0, 0, 0],
            [21, 11, 92, 0, 3466, 2442, 0, 0, -1558, 0, -1306, 0, 0, 0],
            [22, 11, 94, 0, 3466, 2442, 0, 0, -1558, 0, -1306, 0, 0, 0],
            [23, 52, 94, 820, 3466, 3466, 0, 0, -1558, 0, -1306, 0, 0, 0],
            [28, 53, 503, 0, 3466, 3466, 0, 0, -1558, 0, -1306, 0, 0, 1311],
        ])
    // Run right, then release between contacts.
    replay(
        { $0 <= 25 ? 104 : 0 },
        [
            [1, 53, 503, 0, 102, 102, 0, 0, 0, 0, 0, 64, 0, 0],
            [2, 16, 503, 3280, 143, 1167, 3704, 3700, 144, 0, -33, 224, 0, 0],
            [3, 17, 136, 0, 184, 1208, 7408, 7401, 428, 0, -116, 525, 0, 0],
            [8, 17, 140, 0, 389, 1413, 13000, 12992, 2661, -100, -1267, 3058, 1, 1311],
            [16, 17, 146, 0, 717, 1741, 13000, 12992, 5280, -100, -4443, 7258, 2, 1311],
            [25, 17, 140, 0, 1086, 2110, 13000, 12992, 5994, -135, -9009, 11981, 3, 0],
            [26, 17, 141, 0, 1086, 2110, 13000, 12992, 5944, -106, -9527, 12500, 3, 0],
            [34, 17, 147, 0, 1086, 2110, 13000, 12992, 5544, -106, -13671, 0, 0, 0],
            [35, 52, 147, 820, 1086, 2110, 9050, 9042, 5509, -12, -14032, 0, 0, 0],
            [40, 53, 503, 0, 1086, 1086, 0, 0, 5484, 0, -14280, 0, 0, 1311],
        ])
    // Retreat with reversed steering.
    replay(
        { $0 <= 21 ? 10 : 0 },
        [
            [1, 53, 503, 0, 4024, 4024, 0, 0, 0, 0, 0, 0, 0, 0],
            [2, 8, 503, 3280, 3983, 1935, 1975, 1974, 13, 0, -78, 0, 0, 0],
            [3, 9, 46, 0, 3942, 1894, 3950, 3949, 49, 0, -232, 0, 0, 0],
            [11, 9, 53, 0, 3614, 1566, 4710, 4692, 781, 0, -1521, 0, 0, 1311],
            [21, 9, 62, 0, 3204, 1156, 4710, 4692, 2404, 0, -2386, 0, 0, 0],
            [22, 9, 63, 0, 3204, 1156, 760, 757, 2433, 0, -2393, 0, 0, 0],
            [23, 52, 63, 820, 3204, 3204, 0, 0, 2433, 0, -2393, 0, 0, 0],
            [28, 53, 503, 0, 3204, 3204, 0, 0, 2433, 0, -2393, 0, 0, 1311],
        ])
    // Jump back, brake and land.
    replay(
        { $0 <= 3 ? 66 : 0 },
        [
            [1, 53, 503, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            [4, 33, 240, 0, 0, 2048, 0, 0, 0, 0, 0, 0, 0, 0],
            [5, 33, 240, 0, 0, 2048, 9216, 9216, 0, -264, -369, 0, 0, 0],
            [8, 33, 241, 0, 0, 2048, 9216, 9216, 0, -668, -1476, 0, 0, 0],
            [14, 33, 244, 0, 0, 2048, 9216, 9216, 0, 0, -3690, 0, 0, 0],
            [15, 33, 244, 0, 0, 2048, 9216, 9216, 0, 0, -4059, 0, 0, 1311],
            [18, 33, 245, 0, 0, 2048, 5266, 5246, 0, 0, -5007, 0, 0, 1311],
            [19, 33, 246, 0, 0, 2048, 1316, 1311, 0, 0, -5059, 0, 0, 0],
            [20, 33, 246, 0, 0, 2048, 0, 0, 0, 0, -5059, 0, 0, 0],
            [21, 52, 246, 820, 0, 0, 0, 0, 0, 0, -5059, 0, 0, 0],
            [25, 53, 503, 0, 0, 0, 0, 0, 0, 0, -5059, 0, 0, 0],
        ])
    // player_control.c 5932–5941. At dt 157, the strict window is 235,
    // so 1880 is close enough to finish the turn before the next walk key.
    replay(
        { $0 == 1 ? 48 : ($0 > 7 ? 1 : 0) },
        [
            [9, 29, 213, 0, 1645, 1645, 0, 0, 0, 0, 0, 0, 0, 0],
            [10, 29, 214, 0, 1880, 1880, 0, 0, 0, 0, 0, 0, 0, 0],
            [11, 29, 215, 0, 2048, 2048, 5734, 5724, 0, 0, -219, 0, 0, 0],
            [12, 5, 1, 0, 2048, 2048, 5734, 5724, 0, 0, -438, 0, 0, 0],
        ], lines: 607)
    // Simultaneous step buttons turn right, then walk.
    replay(
        { $0 == 1 ? 48 : ($0 > 7 && $0 <= 16 ? 1 : 0) },
        [
            [1, 53, 503, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            [2, 29, 206, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            [6, 29, 210, 0, 984, 984, 0, 0, 0, 0, 0, 0, 0, 1311],
            [9, 29, 213, 0, 1722, 1722, 0, 0, 0, 0, 0, 0, 0, 0],
            [10, 29, 214, 0, 1968, 1968, 0, 0, 0, 0, 0, 0, 0, 0],
            [11, 29, 216, 0, 2048, 2048, 5734, 5724, 0, 0, -229, 0, 0, 0],
            [12, 5, 1, 0, 2048, 2048, 5734, 5724, 0, 0, -458, 0, 0, 0],
            [17, 5, 5, 0, 2048, 2048, 5734, 5724, 0, 0, -1603, 0, 0, 0],
            [18, 5, 6, 0, 2048, 2048, 1784, 1782, 0, 0, -1674, 0, 0, 0],
            [19, 52, 6, 820, 2048, 2048, 0, 0, 0, 0, -1674, 0, 0, 0],
        ])
    // A second tap five updates later still chooses the left turn.
    replay(
        { $0 == 1 ? 16 : ($0 == 6 ? 32 : 0) },
        [
            [1, 53, 503, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            [5, 11, 73, 0, 0, 3072, 0, 0, 0, 0, 0, 0, 0, 0],
            [6, 11, 74, 0, 0, 3072, 0, 0, 0, 0, 0, 0, 0, 0],
            [7, 31, 219, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            [11, 31, 223, 0, 3112, 3112, 0, 0, 0, 0, 0, 0, 0, 1311],
            [13, 31, 225, 0, 2620, 2620, 0, 0, 0, 0, 0, 0, 0, 1311],
            [16, 31, 229, 0, 2048, 2048, 5734, 5724, 0, 0, -229, 0, 0, 0],
            [17, 31, 230, 0, 2048, 2048, 5734, 5724, 0, 0, -458, 0, 0, 0],
            [18, 52, 230, 820, 2048, 2048, 1784, 1782, 0, 0, -529, 0, 0, 0],
            [22, 53, 503, 0, 2048, 2048, 0, 0, 0, 0, -529, 0, 0, 0],
        ])
    // Same C functions plus Player_LowerBodyMoveStateGet. Flat floor,
    // a perpendicular wall at Z 12 m, analytic Q8 rays and a 0.25 m
    // body clearance stub matching the outline fixture.
    func wall(_ height: Float) throws -> TownCollision {
        try combatStreet(walls: [StreetBarrier(start: [-3, -12], end: [3, -12], radius: 0, height: height)])
    }
    street = try wall(2)
    // A 2 m wall triggers stumble at 73 and the impact sound at 80.
    replay(
        { _ in 65 },
        [
            [67, 7, 42, 0, 0, 0, 16384, 16384, 0, 0, 40938, 41294, 8, 1311],
            [72, 7, 28, 0, 0, 0, 16384, 16384, 0, 0, 44218, 44584, 8, 0],
            [73, 7, 30, 0, 0, 0, 16384, 16384, 0, 0, 44874, 0, 0, 0],
            [74, 23, 170, 0, 0, 0, 15068, 15048, 0, 0, 45476, 0, 0, 0],
            [77, 23, 171, 0, 0, 0, 11120, 11076, 0, 0, 46966, 0, 0, 1311],
            [79, 23, 173, 0, 0, 0, 588, 586, 0, 0, 47380, 0, 0, 0],
            [80, 23, 173, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 1314],
            [81, 23, 174, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 0],
            [82, 23, 174, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 1311],
            [85, 23, 176, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 1311],
            [89, 23, 179, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 0],
            [90, 23, 179, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 0],
            [91, 52, 179, 820, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 0],
            [95, 53, 503, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 0],
            [96, 53, 503, 0, 0, 0, 0, 0, 0, 0, 47380, 0, 0, 0],
        ])
    street = try wall(1.25)
    // A 1.25 m wall selects the left stop at the same distance.
    replay(
        { _ in 65 },
        [
            [67, 7, 42, 0, 0, 0, 16384, 16384, 0, 0, 40938, 41294, 8, 1311],
            [72, 7, 28, 0, 0, 0, 16384, 16384, 0, 0, 44218, 44584, 8, 0],
            [73, 7, 30, 0, 0, 0, 16384, 16384, 0, 0, 44874, 0, 0, 0],
            [74, 21, 160, 0, 0, 0, 15397, 15394, 0, 0, 45490, 0, 0, 0],
            [77, 21, 161, 0, 0, 0, 12436, 12414, 0, 0, 47099, 0, 0, 1311],
            [80, 21, 163, 0, 0, 0, 9475, 9440, 0, 0, 48128, 0, 0, 0],
            [82, 21, 164, 0, 0, 0, 7501, 7489, 0, 0, 48128, 0, 0, 1311],
            [85, 21, 166, 0, 0, 0, 4540, 4521, 0, 0, 48128, 0, 0, 1311],
            [88, 21, 168, 0, 0, 0, 1579, 1578, 0, 0, 48128, 0, 0, 0],
            [89, 21, 169, 0, 0, 0, 592, 590, 0, 0, 48128, 0, 0, 0],
            [90, 52, 169, 820, 0, 0, 0, 0, 0, 0, 48128, 0, 0, 0],
            [94, 53, 503, 0, 0, 0, 0, 0, 0, 0, 48128, 0, 0, 0],
            [95, 53, 503, 0, 0, 0, 0, 0, 0, 0, 48128, 0, 0, 0],
        ])
}

// Same EUR lower controller, starting at an active ready key (57/579)
// with a stationary upper body. Compare turn, heading, both speeds and
// native XYZ across guns and pipe. A target lock suppresses sidestepping.
@Test func combatReadyMovement() throws {
    let street = try combatStreet()
    func replay(
        _ keys: (Int) -> Int, locked: Bool = false, weapons: [Weapon] = Weapon.allCases,
        _ rows: [[Int]], line: SourceLocation = #_sourceLocation
    ) {
        for weapon in weapons {
            var player = TownPlayer(collision: street)
            player.place(at: .zero, facing: 0, collision: street)
            let stance = PlayerMotor.Stance(weapon: weapon, phase: .aiming, locked: locked)
            for tick in 1...(rows.last?[0] ?? 1) {
                let mask = keys(tick)
                let input = motorControls(mask)
                player.updateCombat(
                    CombatStep(vCount: 634), controls: input, running: false, stance: stance,
                    health: 409600, contacts: 0, actors: [], collision: street)
                guard let motor = player.motor else {
                    Issue.record("Missing movement state")
                    return
                }
                if let row = rows.first(where: { $0[0] == tick }) {
                    let p = player.position
                    let actual = [
                        tick, motor.yaw, motor.heading, motor.speed, GroanerMovement.q(player.speed),
                        GroanerMovement.q(p.x), GroanerMovement.q(-p.y), GroanerMovement.q(-p.z),
                    ]
                    #expect(actual == row, sourceLocation: line)
                }
            }
        }
    }
    replay(
        { $0 <= 8 ? 1 : 0 },
        [
            [1, 0, 0, 0, 0, 0, 0, 0],
            [2, 0, 0, 1975, 1974, 0, 0, 79],
            [8, 0, 0, 5734, 5724, 0, 0, 1082],
            [13, 0, 0, 5734, 5724, 0, 0, 2227],
            [14, 0, 0, 5734, 5724, 0, 0, 2456],
            [15, 0, 0, 3759, 3753, 0, 0, 2606],
            [16, 0, 0, 1784, 1782, 0, 0, 2677],
            [17, 0, 0, 0, 0, 0, 0, 2677],
        ])
    replay(
        { $0 <= 8 ? 2 : 0 },
        [
            [1, 0, 0, 0, 0, 0, 0, 0],
            [2, 0, 2048, 1975, 1974, 0, 0, -79],
            [8, 0, 2048, 4710, 4692, 0, 0, -1172],
            [14, 0, 2048, 4710, 4692, 0, 0, -2294],
            [15, 0, 2048, 4710, 4692, 0, 0, -2481],
        ])
    replay(
        { $0 <= 13 ? 32 : 0 },
        [
            [1, 0, 0, 0, 0, 0, 0, 0],
            [2, 0, 1024, 0, 0, 0, 0, 0],
            [8, 0, 1024, 1975, 1974, 79, 0, 0],
            [13, 0, 1024, 5120, 5120, 1057, 0, 0],
            [14, 0, 1024, 5120, 5120, 1262, 0, 0],
            [21, 0, 1024, 0, 0, 2048, 0, 0],
            [22, 0, 1024, 0, 0, 2048, 0, 0],
            [23, 0, 0, 0, 0, 2048, 0, 0],
            [24, 0, 0, 0, 0, 2048, 0, 0],
        ])
    replay(
        { $0 <= 4 ? 32 : 2 }, locked: true,
        [
            [1, 0, 0, 0, 0, 0, 0, 0],
            [4, 0, 0, 0, 0, 0, 0, 0],
            [5, 0, 0, 0, 0, 0, 0, 0],
            [6, 0, 2048, 1975, 1974, 0, 0, -79],
            [8, 0, 2048, 4710, 4692, 0, 0, -424],
            [12, 0, 2048, 4710, 4692, 0, 0, -1172],
        ])
    replay(
        { $0 <= 3 ? 8 : ($0 <= 7 ? 4 : 0) }, weapons: [.handgun, .shotgun],
        [
            [1, 71, 71, -2022, -2019, -9, 0, -81],
            [2, 142, 142, -2022, -2019, -27, 0, -161],
            [3, 213, 213, -2022, -2019, -54, 0, -238],
            [4, 141, 141, 2021, 2019, -37, 0, -160],
            [6, 4093, 4093, 2021, 2019, -30, 0, -1],
            [7, 4021, 4021, 2021, 2019, -40, 0, 78],
            [8, 4021, 4021, 46, 45, -41, 0, 78],
            [9, 4021, 4021, 0, 0, -41, 0, 78],
        ])
    replay(
        { $0 <= 3 ? 8 : ($0 <= 7 ? 4 : 0) }, weapons: [.pipe],
        [
            [1, 71, 71, 3137, 3135, 13, 0, 124],
            [2, 142, 142, 3137, 3135, 40, 0, 246],
            [3, 213, 213, 3137, 3135, 80, 0, 364],
            [4, 141, 141, -3137, -3135, 52, 0, 240],
            [6, 4093, 4093, -3137, -3135, 38, 0, -12],
            [7, 4021, 4021, -3137, -3135, 52, 0, -138],
            [8, 4021, 4021, 0, 0, 52, 0, -138],
            [9, 4021, 4021, 0, 0, 52, 0, -138],
        ])
}

// Isolated Player_PositionUpdate with the same input clock and a
// 608 Q12 curb at Z 0.5 m. Hit on update 13 walking or 6 running.
// The rising curb clamps immediately, the drop integrates gravity.
@Test func combatMotorTerrain() throws {
    let time = CombatStep(vCount: 634)
    for armed in [false, true] {
        for weapon in Weapon.allCases {
            for sign in [-1, 1] {
                for run in [false, true] where !armed || !run {
                    let street = try combatStreet(curb: Float(-sign * 608) / 4096)
                    var player = TownPlayer(collision: street)
                    player.place(at: .zero, facing: 0, collision: street)
                    let start = run ? 5 : 12
                    let height = sign == 1 ? [0, 64, 193, 386, 608] : [0, -608, -608, -608, -608]
                    let z = run ? [1479, 2073, 2668, 3264, 3863] : [1998, 2227, 2456, 2685, 2914]
                    let stance = PlayerMotor.Stance(weapon: weapon, phase: armed ? .aiming : .lowered)
                    for i in 1...(start + 4) {
                        player.updateCombat(
                            time, controls: [.forward], running: run, stance: stance,
                            health: 409600, contacts: 0, actors: [], collision: street)
                        if i < start { continue }
                        #expect(GroanerMovement.q(-player.position.y) == height[i - start])
                        #expect(GroanerMovement.q(-player.position.z) == z[i - start])
                        #expect(player.grounded == (i == start || i == start + 4 || sign == -1))
                    }
                }
            }
        }
    }

    // Slope changes velocity, never the controller's requested speed.
    let street = try combatStreet()
    for run in [false, true] {
        var motor = PlayerMotor()
        let grade = run ? SIMD2(0, 2048) : SIMD2(1024, -4096)
        for i in 1...9 {
            motor.update(
                time, controls: run ? [.forward] : [.forward, .right], running: run, stance: .init(),
                position: .zero, facing: motor.yaw, grounded: true, health: 409600, contacts: 0, collision: street)
            if i == (run ? 5 : 6) { #expect(motor.adjustedSpeed(slope: grade) == (run ? 12624 : 3647)) }
        }
        #expect(motor.speed == (run ? 14980 : 5734))
        #expect(motor.adjustedSpeed(slope: grade) == (run ? 12748 : 4252))
    }
}

// A raised weapon prevents the run. The same 4 m/s zone limit must
// never promote a walk into a stumble just because a wall is near.
@Test func combatShortApproach() throws {
    let time = CombatStep(vCount: 634)
    for h: Float in [1, 2] {
        let wall = StreetBarrier(start: [-3, -3], end: [3, -3], radius: 0, height: h)
        let street = try combatStreet(walls: [wall])
        for weapon in Weapon.allCases {
            for armed in [false, true] {
                var player = TownPlayer(collision: street)
                player.place(at: .zero, facing: 0, collision: street)
                let stance = PlayerMotor.Stance(weapon: weapon, phase: armed ? .aiming : .lowered)
                for tick in 1...72 {
                    player.updateCombat(
                        time, controls: [.forward], running: true, stance: stance,
                        health: 409600, contacts: 0, actors: [], collision: street)
                    let motor = try #require(player.motor)
                    if tick == 1 { #expect(motor.state == (armed ? .walk : .run)) }
                    #expect(player.action != .wallStop)
                    if armed { #expect(motor.state == .walk && motor.speed <= 5734) }
                }
                #expect(player.motor?.state == .walk && player.position.z == -2.75)
            }
        }
    }
}

/// Updates of 1/60 s until the gait changes, for a press on every update of one stride.
private func gaitDelays(to motion: PlayerMotor.Motion, prompt: Bool) throws -> [Int] {
    let street = try combatStreet()
    return try (60..<130).map { press in
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: 0, collision: street)
        var tick = 0
        while tick < press + 60 {
            tick += 1
            let running = (motion == .run) == (tick >= press)
            // Walking in circles keeps Harry on the short street.
            player.updateCombat(
                CombatStep(vCount: 262), controls: [.forward, .left], running: running,
                stance: .init(promptGait: prompt), health: 409600, contacts: 0, actors: [], collision: street)
            if tick >= press, try #require(player.motor).state == motion { return tick - press }
        }
        Issue.record("The gait never changed")
        return tick
    }
}

@Test func promptGaitDoesNotWaitForAFootfall() throws {
    for motion in [PlayerMotor.Motion.run, .walk] {
        let original = try #require(try gaitDelays(to: motion, prompt: false).max())
        let prompt = try #require(try gaitDelays(to: motion, prompt: true).max())
        print("gait delay, updates:", motion, "original", original, "prompt", prompt)
        #expect(original >= 15 && prompt <= 1)
    }
}

@Test func promptGaitJoinsTheSamePhase() {
    for key in 1...23 {
        let run = GaitLink.runKey(fromWalk: key)
        #expect((26...45).contains(run))
        #expect(GaitLink.walkStride.contains(key) == GaitLink.runStride.contains(run))
    }
    for key in 26...45 {
        let walk = GaitLink.walkKey(fromRun: key)
        #expect((1...23).contains(walk))
        #expect(GaitLink.runStride.contains(key) == GaitLink.walkStride.contains(walk))
    }
}
