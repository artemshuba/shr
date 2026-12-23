import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// EUR ae9ba34f, func_8007D090 in isolation. Bone writes stubbed, match
// mode off. field_100 is the incoming poll counter, angles in 1/4096 turn.
@Test func combatFlexRate() {
    let raises = [
        [0, 0, 30, 66, 105, 152, 200, 252, 315, 376, 450, 520, 594, 640, 640, 640],
        [0, 0, 0, -38, -80, -126, -180, -235, -300, -364, -432, -513, -590, -640, -640, -640],
    ]
    let turns = [
        [298, 273, 246, 217, 186, 218, 112, 74, 34, -8, -52, -109, -158, -209, -262, -317, -390],
        [-298, -266, -232, -196, -158, -198, -70, -25, 22, 71, 132, 186, 242, 300, 360, 437, 502],
    ]
    let immediate = [[31, 66, 105, 152, 200, 258, 315], [38, 80, 129, 180, 235, 300, 364]]
    for (i, gun) in [Weapon.handgun, .shotgun].enumerated() {
        let sign = i == 0 ? 1 : -1
        for (n, expected) in raises[i].enumerated() {
            let pair = PlayerFlex.rotation(
                gun, x: sign * 811, y: sign * 785, poll: n, from: 0, immediate: false, delta: 162)
            #expect(pair.0 == expected && pair.1 == max(-384, min(384, expected)))
        }
        for (n, expected) in turns[i].enumerated() {
            let pair = PlayerFlex.rotation(
                gun, x: -sign * 790, y: -sign * 780, poll: n, from: sign * 298,
                immediate: true, delta: n == 5 ? 90 : 163)
            #expect(pair.0 == expected && pair.1 == -sign * 384)
        }
        for (n, expected) in immediate[i].enumerated() {
            let pair = PlayerFlex.rotation(gun, x: 607, y: 401, poll: n, from: 0, immediate: true, delta: 163)
            #expect(pair.0 == expected && pair.1 == expected)
        }

        // A manual turn snapshots the previous pitch. The active end key
        // clears the counter. Freeze and the first tail poll are distinct.
        var flex = PlayerFlex()
        flex.aim(
            weapon: gun, phase: .locked, inclination: 1024 + sign * 298,
            direction: 12, body: 3980, aligned: true, delta: 162)
        #expect(flex.pitch == sign * 298 && flex.yaw == 128)
        flex.changeTarget()
        for (n, value) in turns[i].enumerated().dropFirst() {
            flex.aim(
                weapon: gun, phase: .switching, inclination: 1024 - sign * 790,
                direction: 1024 - sign * 780, body: 1024, aligned: true, delta: n == 5 ? 90 : 163)
            #expect(flex.pitch == value && flex.yaw == -sign * 384)
        }
        flex.aim(weapon: gun, phase: .locked, inclination: 995, direction: 2048, body: 0, aligned: true, delta: 162)
        #expect(flex.pitch == -29 && flex.yaw == 384)
        flex.aim(weapon: gun, phase: .locked, inclination: 1053, direction: 0, body: 2048, aligned: true, delta: 162)
        flex.lower(delta: 0)
        #expect(flex.pitch == 29 && flex.yaw == -384)
        for expected in [-371, -358, -345, -332, -319, -306] {
            flex.lower(delta: 75)
            #expect(flex.pitch == 0 && flex.yaw == expected)
        }
    }
}

// ae9ba34f EUR. Independent byte sampler of HB_BASE and HB_WEP4/52.
// Anim_BonesUpdate, libkmath.s 66–189 and 404–511 (GTE shifts, original
// sine table), Bone_ExtraRotationSet and Vw_MultiplyAndTransformMatrix.
// Rows hold bank, pitch, yaw, then Q8 origins of 1,4,8,10 and flash.
// No screen projection, idle smoothing, or floating transform tolerance.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatFlexBones() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let lower = PoseSample(frame: 24, next: 25, fraction: 0.75)
    let upper = PoseSample(frame: 591, next: 592, fraction: 0.5)
    let position = SIMD3<Float>(-22031, 19, -638777) / 4096
    let rows = [
        [
            4, -640, -384, -1379, -281, 39926, -1361, -360, 39969, -1342, -367, 39894, -1325, -304, 39963, -1292, -265,
            40009,
        ],
        [4, -1, 0, -1379, -281, 39926, -1377, -368, 39959, -1406, -369, 39887, -1323, -360, 39932, -1259, -373, 39955],
        [4, 0, 0, -1379, -281, 39926, -1377, -368, 39959, -1406, -369, 39887, -1323, -360, 39932, -1259, -373, 39955],
        [4, 1, 0, -1379, -281, 39926, -1377, -368, 39959, -1406, -369, 39887, -1323, -360, 39932, -1259, -373, 39955],
        [
            4, 640, 384, -1379, -281, 39926, -1380, -358, 39977, -1446, -354, 39936, -1360, -396, 39944, -1311, -444,
            39953,
        ],
        [
            52, 640, -384, -1379, -281, 39926, -1436, -350, 39952, -1424, -355, 39876, -1403, -392, 39962, -1391, -456,
            40046,
        ],
        [
            52, -640, 384, -1379, -281, 39926, -1336, -362, 39913, -1398, -359, 39866, -1324, -302, 39885, -1238, -241,
            39878,
        ],
        [
            52, -25, 384, -1379, -281, 39926, -1358, -370, 39944, -1422, -367, 39899, -1327, -357, 39892, -1225, -367,
            39865,
        ],
        [
            52, 22, 384, -1379, -281, 39926, -1361, -369, 39946, -1424, -367, 39902, -1329, -361, 39894, -1228, -377,
            39868,
        ],
    ]
    for row in rows {
        let weapon: Weapon = row[0] == 4 ? .handgun : .shotgun
        let arm = assets[weapon]
        var origins = [Int]()
        var axes = [SIMD3<Int>]()
        for index in [1, 4, 8, 10] {
            let bone = assets.hero.motion.combatBone(
                index, bank: arm.bank, lower: lower, upper: upper,
                position: position, heading: 731, pitch: row[1], yaw: row[2])
            origins += [bone.offset.x, bone.offset.y, bone.offset.z]
            if index != 10 { axes += [bone.x, bone.y, bone.z] }
        }
        if row[1] == -25 {
            #expect(
                axes == [
                    [-3301, 491, 2315], [523, 4035, -128], [-2321, 201, -3324],
                    [-2102, -2198, 2563], [2280, 1354, 2998], [-2528, 3031, 578],
                    [130, -2738, 2921], [-2328, 2335, 2284], [-3260, -1788, -1478],
                ])
        }
        let anchors = arm.anchors(
            hero: assets.hero, locomotion: lower, upper: upper,
            position: position, heading: 731 * .pi / 2048,
            pitch: Float(row[1]) * .pi / 2048, yaw: Float(row[2]) * .pi / 2048)
        #expect(anchors.hand * 256 == SIMD3<Float>(Float(row[12]), -Float(row[13]), -Float(row[14])))
        let v = anchors.tip * 256
        origins += [Int(v.x), Int(-v.y), Int(-v.z)]
        #expect(origins == Array(row.dropFirst(3)))
    }
}

// ae9ba34f EUR. Isolated lower, upper and combat-state updates, followed
// by the two masked animation calls with vCount 625 (162 Q12), starting
// at stable 503. Flat surface, aligned retained lock or empty search,
// no wall or finisher, injected buttons. At tick 14 the reload fixtures
// replace the magazine with an empty one and a spare. Rows are tick,
// lower and upper (status, key, time fraction or link alpha), then hand
// XYZ in native Q8 from the independent PAL byte sampler in combatFlexBones.
// Grip comparisons use zero root, yaw and flex to isolate track selection.
private func weaponPoseChecks(_ assets: CombatAssets? = nil) throws {
    enum Route { case locked, pipe, reload, walk, gait, turn }
    typealias Cursor = (status: Int, key: Int, fraction: Int)
    typealias Checkpoint = (tick: Int, lower: Cursor, upper: Cursor, hand: SIMD3<Int>)

    func check(_ route: Route, _ weapon: Weapon, _ rows: [Checkpoint]) throws {
        let locked = route == .locked || (route == .walk && weapon != .pipe)
        var fixture = RangeFixture(distance: locked ? 6 : 25, second: [-5.5, -120])
        fixture.tap(.select(weapon))
        if route != .gait && route != .turn { fixture.scene.key(.aim, down: true) }
        let step = CombatStep(vCount: 625)
        let lastTick = try #require(rows.last?.tick)
        for t in 1...lastTick {
            var controls: Set<Control> = []
            switch route {
            case .locked:
                if t == 13 { fixture.tap(.attack) }
                if t == 29 { fixture.scene.key(.aim, down: false) }
            case .pipe: if t == 13 { fixture.scene.key(.aim, down: false) }
            case .reload:
                if t == 14 {
                    fixture.scene.ammunition = CombatAmmunition(
                        unlimited: false,
                        inventory: [
                            weapon: .init(loaded: 0, reserve: 1)
                        ])
                    fixture.tap(.attack)
                }
            case .walk: if (5...16).contains(t) { controls = [.forward] }
            case .turn: if t <= 11 { controls = [.right] }
            case .gait: controls = [.forward]
            }
            fixture.scene.clearSounds()
            fixture.scene.tick(
                step, player: &fixture.player, controls: controls, running: route == .gait && t > 7,
                collision: fixture.collision)
            guard let row = rows.first(where: { $0.tick == t }) else { continue }
            let motor = try #require(fixture.player.motor)
            let lower = motor.legs.sample
            let upper = fixture.scene.torsoPose ?? lower
            let status = fixture.scene.track?.status ?? motor.torso.status
            let lowerCursor: Cursor = (motor.legs.status, lower.frame, Int(lower.fraction * 4096))
            let upperCursor: Cursor = (status, upper.frame, Int(upper.fraction * 4096))
            #expect(lowerCursor == row.lower, "\(route) \(weapon) tick \(t)")
            #expect(upperCursor == row.upper, "\(route) \(weapon) tick \(t)")
            guard let assets else { continue }
            let arm = assets[weapon]
            let points = arm.anchors(
                hero: assets.hero, locomotion: lower, upper: upper,
                position: .zero, heading: 0, pitch: 0, yaw: 0)
            let hand = points.hand * 256
            #expect(SIMD3(Int(hand.x), Int(-hand.y), Int(-hand.z)) == row.hand, "\(route) \(weapon) tick \(t)")
            let running = fixture.player.action == .run
            let mesh = arm.vertices(
                hero: assets.hero, locomotion: lower, from: nil, blend: 1,
                upper: fixture.scene.torsoPose, weight: 1, pitch: 0, running: running)
            let visible = assets.hero.hands.compactMap { id, range in
                mesh.hero[range].contains { $0 != .zero } ? id : nil
            }.sorted()
            // Player_AnimUpdate Switch0/1 and WorldGfx_HarryMeshSwap.
            let right = weapon == .rifle ? 22 : (weapon.isMelee ? 20 : 21)
            #expect(visible == [route == .gait && t >= 14 ? 18 : 17, right])
            if weapon == .rifle && route == .locked {
                // env_effects.c 2140, 2323. Joint 10, local (-2,-35,221).
                let tips: [Int: SIMD3<Float>] = [
                    2: [69, 46, -55], 14: [28, 315, -158],
                    15: [47, 331, -137], 28: [28, 318, -155], 38: [36, 107, -172],
                ]
                if let expected = tips[t] {
                    #expect(arm.tip == SIMD3<Int>(-2, -35, 221) && points.tip * 256 == expected)
                }
            }
        }
    }
    try check(
        .locked, .rifle,
        [
            (tick: 1, lower: (53, 503, 1620), upper: (53, 503, 1620), hand: [60, -254, -2]),
            (tick: 2, lower: (65, 588, 0), upper: (65, 588, 0), hand: [59, -253, -2]),
            (tick: 12, lower: (65, 597, 0), upper: (65, 597, 0), hand: [30, -280, -55]),
            (tick: 13, lower: (65, 597, 0), upper: (65, 597, 0), hand: [30, -280, -55]),
            (tick: 14, lower: (61, 598, 0), upper: (61, 598, 0), hand: [30, -280, -55]),
            (tick: 15, lower: (61, 598, 2592), upper: (61, 598, 2592), hand: [42, -286, -66]),
            (tick: 28, lower: (61, 606, 3520), upper: (61, 606, 3520), hand: [30, -281, -57]),
            (tick: 29, lower: (61, 607, 0), upper: (61, 607, 0), hand: [30, -280, -55]),
            (tick: 30, lower: (61, 607, 0), upper: (61, 607, 0), hand: [30, -280, -55]),
            (tick: 31, lower: (61, 607, 0), upper: (61, 607, 0), hand: [30, -280, -55]),
            (tick: 32, lower: (67, 597, 0), upper: (67, 597, 0), hand: [30, -280, -55]),
            (tick: 38, lower: (67, 589, 3608), upper: (67, 589, 3608), hand: [62, -260, 25]),
            (tick: 39, lower: (67, 588, 2844), upper: (67, 588, 2844), hand: [62, -256, 18]),
            (tick: 40, lower: (67, 588, 0), upper: (67, 588, 0), hand: [59, -253, -2]),
            (tick: 41, lower: (52, 588, 810), upper: (52, 588, 810), hand: [60, -253, -1]),
        ])
    try check(
        .reload, .rifle,
        [
            (tick: 1, lower: (53, 503, 1620), upper: (53, 503, 1620), hand: [60, -254, -2]),
            (tick: 2, lower: (59, 588, 0), upper: (59, 588, 0), hand: [59, -253, -2]),
            (tick: 12, lower: (59, 597, 0), upper: (59, 597, 0), hand: [30, -280, -55]),
            (tick: 13, lower: (59, 597, 0), upper: (59, 597, 0), hand: [30, -280, -55]),
            (tick: 14, lower: (59, 597, 0), upper: (59, 597, 0), hand: [30, -280, -55]),
            (tick: 15, lower: (63, 608, 0), upper: (63, 608, 0), hand: [30, -280, -55]),
            (tick: 45, lower: (63, 631, 2992), upper: (63, 631, 2992), hand: [25, -277, -64]),
            (tick: 46, lower: (63, 632, 2136), upper: (63, 632, 2136), hand: [24, -277, -64]),
            (tick: 47, lower: (63, 633, 1280), upper: (63, 633, 1280), hand: [24, -276, -66]),
            (tick: 57, lower: (63, 641, 912), upper: (63, 641, 912), hand: [26, -283, -55]),
            (tick: 58, lower: (63, 642, 0), upper: (63, 642, 0), hand: [30, -280, -55]),
            (tick: 59, lower: (63, 642, 0), upper: (57, 587, 0), hand: [30, -280, -55]),
            (tick: 60, lower: (63, 642, 0), upper: (57, 587, 0), hand: [30, -280, -55]),
        ])
    try check(
        .locked, .handgun,
        [
            (tick: 1, lower: (53, 503, 1620), upper: (53, 503, 1620), hand: [60, -254, -2]),
            (tick: 2, lower: (65, 570, 0), upper: (65, 570, 0), hand: [28, -273, -8]),
            (tick: 11, lower: (65, 591, 1464), upper: (65, 591, 1464), hand: [8, -358, 50]),
            (tick: 12, lower: (65, 592, 0), upper: (65, 592, 0), hand: [7, -362, 50]),
            (tick: 13, lower: (65, 592, 0), upper: (65, 592, 0), hand: [7, -362, 50]),
            (tick: 14, lower: (61, 594, 0), upper: (61, 594, 0), hand: [2, -346, 51]),
            (tick: 15, lower: (61, 594, 4050), upper: (61, 594, 4050), hand: [3, -347, 45]),
            (tick: 25, lower: (61, 604, 0), upper: (61, 604, 0), hand: [7, -362, 50]),
            (tick: 26, lower: (61, 604, 0), upper: (61, 604, 0), hand: [7, -362, 50]),
            (tick: 29, lower: (61, 604, 0), upper: (61, 604, 0), hand: [7, -362, 50]),
            (tick: 30, lower: (67, 579, 0), upper: (67, 579, 0), hand: [11, -352, 46]),
            (tick: 31, lower: (67, 577, 2522), upper: (67, 577, 2522), hand: [9, -346, 46]),
            (tick: 36, lower: (67, 570, 2844), upper: (67, 570, 2844), hand: [23, -278, -12]),
            (tick: 37, lower: (67, 570, 0), upper: (67, 570, 0), hand: [28, -273, -8]),
            (tick: 38, lower: (52, 570, 810), upper: (52, 570, 810), hand: [33, -271, -10]),
        ])
    try check(
        .locked, .shotgun,
        [
            (tick: 11, lower: (65, 591, 1464), upper: (65, 591, 1464), hand: [8, -358, 50]),
            (tick: 12, lower: (65, 592, 0), upper: (65, 592, 0), hand: [7, -362, 50]),
            (tick: 14, lower: (61, 594, 0), upper: (61, 594, 0), hand: [2, -346, 51]),
            (tick: 15, lower: (61, 594, 3564), upper: (61, 594, 3564), hand: [2, -346, 46]),
            (tick: 26, lower: (61, 604, 0), upper: (61, 604, 0), hand: [7, -362, 50]),
            (tick: 27, lower: (61, 604, 0), upper: (61, 604, 0), hand: [7, -362, 50]),
            (tick: 30, lower: (67, 579, 0), upper: (67, 579, 0), hand: [11, -352, 46]),
            (tick: 31, lower: (67, 577, 1712), upper: (67, 577, 1712), hand: [10, -345, 46]),
            (tick: 35, lower: (67, 571, 368), upper: (67, 571, 368), hand: [21, -281, -13]),
            (tick: 36, lower: (67, 570, 0), upper: (67, 570, 0), hand: [28, -273, -8]),
            (tick: 37, lower: (67, 570, 0), upper: (67, 570, 0), hand: [28, -273, -8]),
        ])
    try check(
        .pipe, .pipe,
        [
            (tick: 2, lower: (57, 568, 0), upper: (57, 568, 0), hand: [60, -254, -2]),
            (tick: 8, lower: (57, 578, 2780), upper: (57, 578, 2780), hand: [-6, -237, 44]),
            (tick: 9, lower: (57, 579, 0), upper: (57, 579, 0), hand: [-6, -236, 45]),
            (tick: 10, lower: (57, 579, 0), upper: (57, 579, 0), hand: [-6, -236, 45]),
            (tick: 13, lower: (57, 579, 0), upper: (57, 579, 0), hand: [-6, -236, 45]),
            (tick: 14, lower: (65, 579, 0), upper: (65, 579, 0), hand: [-6, -236, 45]),
            (tick: 15, lower: (65, 577, 1712), upper: (65, 577, 1712), hand: [-4, -240, 46]),
            (tick: 20, lower: (65, 569, 2080), upper: (65, 569, 2080), hand: [57, -250, 24]),
        ])
    try check(
        .reload, .handgun,
        [
            (tick: 14, lower: (57, 579, 0), upper: (57, 579, 0), hand: [11, -352, 46]),
            (tick: 15, lower: (63, 605, 0), upper: (63, 605, 0), hand: [7, -362, 50]),
            (tick: 47, lower: (63, 642, 3968), upper: (63, 642, 3968), hand: [6, -343, 52]),
            (tick: 59, lower: (63, 657, 848), upper: (63, 657, 848), hand: [14, -349, 47]),
            (tick: 60, lower: (63, 658, 0), upper: (63, 658, 0), hand: [11, -352, 46]),
            (tick: 61, lower: (63, 658, 0), upper: (57, 579, 0), hand: [11, -352, 46]),
            (tick: 62, lower: (63, 658, 0), upper: (57, 579, 0), hand: [11, -352, 46]),
        ])
    try check(
        .reload, .shotgun,
        [
            (tick: 15, lower: (63, 605, 0), upper: (63, 605, 0), hand: [7, -362, 50]),
            (tick: 50, lower: (63, 628, 2182), upper: (63, 628, 2182), hand: [22, -303, 15]),
            (tick: 68, lower: (63, 640, 2602), upper: (63, 640, 2602), hand: [11, -349, 43]),
            (tick: 69, lower: (63, 641, 0), upper: (63, 641, 0), hand: [11, -352, 46]),
            (tick: 70, lower: (63, 641, 0), upper: (57, 579, 0), hand: [11, -352, 46]),
            (tick: 71, lower: (63, 641, 0), upper: (57, 579, 0), hand: [11, -352, 46]),
        ])
    try check(
        .walk, .handgun,
        [
            (tick: 5, lower: (65, 577, 488), upper: (65, 577, 488), hand: [11, -344, 46]),
            (tick: 6, lower: (5, 1, 0), upper: (65, 579, 2016), hand: [15, -352, 50]),
            (tick: 9, lower: (5, 3, 2500), upper: (65, 586, 2504), hand: [23, -339, 51]),
            (tick: 12, lower: (5, 6, 904), upper: (65, 592, 0), hand: [15, -350, 54]),
            (tick: 18, lower: (5, 11, 1808), upper: (65, 592, 0), hand: [23, -362, 54]),
            (tick: 19, lower: (57, 570, 0), upper: (65, 592, 0), hand: [3, -366, 50]),
            (tick: 20, lower: (57, 571, 1574), upper: (65, 592, 0), hand: [-1, -366, 44]),
            (tick: 26, lower: (57, 579, 0), upper: (65, 592, 0), hand: [7, -362, 50]),
        ])
    try check(
        .walk, .shotgun,
        [
            (tick: 5, lower: (65, 577, 488), upper: (65, 577, 488), hand: [11, -344, 46]),
            (tick: 6, lower: (5, 1, 0), upper: (65, 579, 2016), hand: [15, -352, 50]),
            (tick: 12, lower: (5, 6, 904), upper: (65, 592, 0), hand: [15, -350, 54]),
            (tick: 19, lower: (57, 570, 0), upper: (65, 592, 0), hand: [3, -366, 50]),
            (tick: 20, lower: (57, 571, 2384), upper: (65, 592, 0), hand: [-1, -366, 43]),
            (tick: 25, lower: (57, 579, 0), upper: (65, 592, 0), hand: [7, -362, 50]),
        ])
    try check(
        .walk, .pipe,
        [
            (tick: 9, lower: (57, 579, 0), upper: (57, 579, 0), hand: [-6, -236, 45]),
            (tick: 10, lower: (57, 579, 0), upper: (57, 579, 0), hand: [-6, -236, 45]),
            (tick: 11, lower: (5, 1, 0), upper: (57, 579, 0), hand: [-6, -256, 77]),
            (tick: 12, lower: (5, 1, 3564), upper: (57, 579, 0), hand: [-6, -256, 77]),
            (tick: 18, lower: (5, 7, 372), upper: (57, 579, 0), hand: [-2, -245, 77]),
        ])
    for weapon in Weapon.allCases {
        try check(
            .gait, weapon,
            [
                (tick: 1, lower: (53, 503, 1620), upper: (53, 503, 1620), hand: [60, -254, -2]),
                (tick: 2, lower: (5, 1, 0), upper: (5, 1, 0), hand: [51, -251, 2]),
                (tick: 13, lower: (5, 10, 2340), upper: (5, 10, 2340), hand: [62, -253, -6]),
                (tick: 14, lower: (0, 10, 1620), upper: (0, 10, 1620), hand: [58, -247, 20]),
                (tick: 15, lower: (0, 10, 3240), upper: (0, 10, 3240), hand: [50, -237, 46]),
                (tick: 16, lower: (7, 36, 0), upper: (7, 36, 0), hand: [47, -231, 60]),
                (tick: 17, lower: (7, 37, 764), upper: (7, 37, 764), hand: [46, -243, 71]),
            ])
    }
    for weapon in Weapon.allCases {
        try check(
            .turn, weapon,
            [
                (tick: 1, lower: (27, 193, 0), upper: (53, 503, 1620), hand: [60, -250, -2]),
                (tick: 2, lower: (27, 193, 2430), upper: (27, 193, 0), hand: [48, -252, -19]),
                (tick: 11, lower: (27, 198, 3820), upper: (27, 198, 1390), hand: [48, -252, -19]),
                (tick: 12, lower: (52, 198, 810), upper: (27, 198, 3820), hand: [48, -253, -19]),
                (tick: 13, lower: (52, 198, 1620), upper: (52, 198, 810), hand: [50, -254, -17]),
                (tick: 17, lower: (53, 503, 0), upper: (52, 198, 4050), hand: [60, -254, -2]),
                (tick: 18, lower: (53, 503, 1620), upper: (53, 503, 0), hand: [60, -254, -2]),
                (tick: 19, lower: (53, 503, 3240), upper: (53, 503, 1620), hand: [60, -254, -2]),
            ])
    }
}

@Test func combatWeaponPose() throws {
    try weaponPoseChecks()
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatWeaponGrip() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    try weaponPoseChecks(CombatAssets(Library(url: URL(fileURLWithPath: path))))
}

// EUR ae9ba34, weapon_data.c, WEAPON_ATTACK, combat.c:20-26, 447-457.
// Each entry is 0x18 bytes in the matched 70-row array at 0x800ad0c4.
// The gun slots use 0x00 and 0x5c for the spread byte. Zero upper
// nibble means a step of 16. Kick/stomp here precede the finisher bonus.
@Test func combatActiveWeaponRows() throws {
    let melee: [(MeleeSweep.Attack, Int, Int, Int, Int, Int, Int, Int, SIMD3<Int>)] = [
        (.light, 1, 70, 3, 7, 4, -409, 4096, [1638, 2048, 1228]),
        (.kick, 8, 100, 2, 13, 7, 0, 2048, [819, 1228, 1638]),
        (.stomp, 9, 100, 3, 8, 5, 0, 409, [819, 1228, 1638]),
        (.heavy, 11, 90, 4, 12, 6, -409, 4096, [1638, 819, 1228]),
        (.chained, 21, 50, 3, 5, 3, -409, 4096, [1638, 2048, 1228]),
        (.bite, 43, 10, 2, 8, 2, 409, 1638, [1228, 1228, 0]),
    ]
    for (attack, row, damage, blood, start, count, lo, hi, box) in melee {
        #expect(attack.rawValue == row && attack.damage == damage && attack.bloodSize == blood)
        #expect(attack.window == start...(start + count))
        #expect(attack.limits.min == lo && lo + attack.limits.length == hi)
        #expect(attack.limits.size == box)
    }
    #expect(Weapon.pipe.gun == nil && Weapon.pipe.capacity == 0)
    for (weapon, row, capacity, damage, blood, pellets, error, ring, step) in [
        (Weapon.handgun, 32, 15, 100, 3, 1, 68, 4096, 16),
        (Weapon.shotgun, 34, 6, 50, 2, 12, 170, 341, 5),
    ] {
        let gun = try #require(weapon.gun)
        #expect(gun.row == row && gun.capacity == capacity && gun.range == 12)
        #expect(gun.damage == damage && gun.bloodSize == blood)
        #expect(gun.pellets == pellets && gun.inaccuracy == error)
        #expect(gun.ring == ring && gun.step == step)
    }
}

// Direct calls on the player's disc. Addresses come from EUR sym.bodyprog.txt
// and object offsets, independently checked in Tools/SH1Analysis/combat_pal.py.
// The last call belongs to the Groaner jump handler in combatGroanerDispatch.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatPALBindings() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let start = try disc.file("VIN/MAP0_S00.BIN")
    let street = try disc.file("VIN/MAP2_S00.BIN")
    try start.check(0, 0xd824)
    try street.check(0, 0x1b660)
    func jal(_ address: Int) -> Int { 0x0c000000 | ((address >> 2) & 0x03ffffff) }
    for pc in [0xc3e8, 0xd820] { #expect(start.u32(pc) == jal(0x80089cc8)) }  // AttackPerform
    #expect(street.u32(0x6914) == jal(0x8006d5f0))  // GeomAndCharaTraceGet
    for pc in [0x13410, 0x137f4] { #expect(street.u32(pc) == jal(0x8006d724)) }  // Alt
    for pc in [0x19110, 0x19274] { #expect(street.u32(pc) == jal(0x80089fc4)) }  // AttackUpdate
    #expect(street.u32(0x1b608) == 0x24040001)  // requested
    #expect(street.u32(0x1b614) == 0x24050000 | MeleeSweep.Attack.bite.rawValue)
    #expect(street.u32(0x1b628) == 0x2442f334)  // Y - 3276
    #expect(street.u32(0x1b654) == 0x24020400)  // pitch 1024
    #expect(street.u32(0x1b65c) == jal(0x80089cc8))
}

// ae9ba34 EUR. The HB_BASE parent table and the two weapon banks
// produce independent Q8 transforms for hands 6 and 10. Offsets from
// env_effects.c 2155–2163. Check both tools with no flex at the origin.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatMotorAnchors() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let rows: [(Weapon, Int, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
        (.chainsaw, 573, [16, -287, 68], [-26, -300, 54], [-15, -272, 114]),
        (.chainsaw, 580, [12, -254, 45], [-24, -251, 68], [-13, -223, 87]),
        (.drill, 577, [39, -281, -70], [9, -292, -23], [36, -253, -9]),
        (.drill, 580, [35, -284, -42], [-59, -334, -6], [13, -258, 16]),
    ]
    for (weapon, key, right, left, exhaust) in rows {
        let pose = PoseSample(frame: key)
        let hands = assets.motorAnchors(
            weapon, lower: pose, upper: pose, action: nil,
            position: .zero, heading: 0, pitch: 0, yaw: 0)
        let q8 = SIMD3<Float>(256, -256, -256)
        #expect(hands.right * q8 == right && hands.left * q8 == left)
        #expect(hands.exhaust * q8 == exhaust)
    }
}
