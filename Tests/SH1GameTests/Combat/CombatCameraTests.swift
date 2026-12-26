import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private let groanerAnchor = CameraAnchor(lift: 179 * 16)

// ae9ba34 EUR vc_main.c 365–396 and 871–961. Two Groaners in slot
// order at X 1 and 2. Carry deathTimer across both 0 and -1 health.
@Test func combatCameraChoice() {
    var actors = [
        CameraEnemy.Actor(position: [1, 0, 0], health: 1, knockedDown: false, anchor: groanerAnchor),
        CameraEnemy.Actor(position: [2, 0, 0], health: 1, knockedDown: false, anchor: groanerAnchor),
    ]
    var tracker = CameraEnemy.Tracker()
    func choose(_ elapsed: Int = 0, lock: Int? = nil, frozen: Bool = false) -> Int? {
        tracker.update(center: .zero, elapsed: elapsed, aimedAt: lock, count: actors.count, frozen: frozen) {
            actors[$0]
        }?.slot
    }
    #expect(choose() == 0)
    actors[0].knockedDown = true
    #expect(choose() == 1)
    #expect(choose(lock: 0) == 0)
    #expect(choose() == 1)
    actors[1].knockedDown = true
    #expect(choose() == 0)
    actors[0].knockedDown = false
    actors[1].knockedDown = false
    actors[0].health = 0
    #expect(choose() == 0)
    #expect(choose(6143) == 0)
    actors[0].health = -1
    #expect(choose(1) == 0)
    #expect(choose(1) == 1)
    actors[0].health = 0
    #expect(choose(1) == 0)
    actors[0].hidden = true
    #expect(choose(1) == 1)
    #expect(choose(1, frozen: true) == nil)
    actors[0].hidden = false
    actors[0].health = 1
    actors[0].position = [2, 7, 0]
    #expect(choose() == 0)  // horizontal tie, first slot
    actors[0].health = -1
    #expect(choose(1) == 0)  // positive health reset the timer
    actors[0].position = [9, 0, -12]
    actors[1].position = [15, 0, 0]
    #expect(choose() == nil)
    actors[1].position.x -= 1.0 / 4096
    #expect(choose() == 1)
}

// EUR vcSetNearRoadAryByCharaPos, vcSetCurNearRoadInVC_WORK and
// vcMakeFarWatchTgtPos with SLES-01514 MAP0_S00 +0x3d0. Inject a
// stationary subject and the first cut of referenceTrajectory. Host
// atan2, sine and integer square root. Test both sides of 2 and 4 m.
@Test(.needsDisc)
func combatCameraRoads() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let zones = map.cameraZones
    #expect(zones.filter(\.requiresEnemy).map(\.id) == [76, 77])
    #expect(zones.filter(\.excludesEnemy).map(\.id) == [1, 73, 74, 75])

    // Toggle the enemy in place. A disabled previous road must not
    // retain its hysteresis margin. The initial cut is supplied by SHR.
    var roads = CameraRoads(zones)
    let crossings: [(Float, Float, [Int], [Bool])] = [
        (-6.0703125, -152.95703125, [26, 26, 26], [true, false, false]),
        (4.3125, -266, [73, 76, 73], [true, true, true]),
        (2, -267, [74, 76, 74], [true, false, false]),
        (2, -273, [75, 77, 75], [true, true, true]),
        (4.3125, -270, [74, 77, 74], [true, false, true]),
        (180, -117, [1, 0, 1], [false, false, false]),
    ]
    for (x, z, ids, cuts) in crossings {
        for i in ids.indices {
            let cut = roads.select(at: [x, z], travel: [0, 1], hasEnemy: i == 1)
            #expect(roads.current?.id == ids[i])
            #expect(cut == cuts[i])
        }
    }

    let start = SIMD3<Float>(-24864, 0, -626512) / 4096
    let eye = SIMD3<Float>(-22744, 10239, -636529) / 4096
    let lens = EventLens()
    var subject = CameraSubject(position: start, yaw: .pi, speed: 0, turnRate: 0, heading: .pi)
    var tracker = CameraEnemy.Tracker()
    let turn = Float.pi / 2048
    // Distance in, distance measured by vwRet3DLength, forward reach,
    // yaw and pitch after vcAdjustWatchYLimitHighWhenFarView. At 15 m
    // the slot is absent. Self-view rate is zero on this chase road.
    let samples: [(Int, Int?, Int, Int, Int)] = [
        (61440, nil, 40960, -2021, 193), (61439, 61296, 40960, -2021, 193),
        (16385, 16384, 13517, -1989, 197), (16384, 16384, 13517, -1989, 197),
        (16383, 16350, 13483, -1989, 197), (12288, 12288, 9421, -1977, 235),
        (8193, 8192, 5325, -1958, 290), (8192, 8192, 5325, -1958, 290), (8191, 8175, 5308, -1958, 290),
        (6963, 6945, 4086, -1951, 311), (6962, 6945, 4086, -1951, 311),
        (4096, 4096, 2410, -1938, 345), (0, 0, 1638, -1931, 363),
    ]
    func check(
        _ x: Int, _ distance: Int?, _ reach: Int, _ yaw: Int, _ pitch: Int,
        health: Int = 1, delta: Int = 164
    ) {
        subject.enemy = tracker.update(center: subject.center, elapsed: delta, aimedAt: nil, count: 1) { _ in
            .init(
                position: start + [Float(x) / 4096, 0, 0], health: health, knockedDown: false,
                anchor: groanerAnchor)
        }
        #expect(subject.enemy?.distance == distance)
        #expect(subject.enemy?.slot == (distance == nil ? nil : 0))
        if let enemy = subject.enemy {
            let at = enemy.farWatch(from: subject, size: .wide)
            #expect((at - start) * 4096 == SIMD3<Float>(0, 2864, Float(reach)))
        }
        for far in [false, true] {
            var camera = RoadCamera(zones: zones)
            camera.update(subject, seconds: 164 / 4096, farView: far, lens: lens)
            #expect(camera.zoneID == 26)
            guard case .chase = camera.view else {
                Issue.record("Expected chase")
                return
            }
            #expect(simd_distance(camera.pose.position, eye) < 0.015)
            #expect(lens.projection == 240)
            let expectedYaw = far ? Float(yaw) * turn : -2.982059
            let expectedPitch = far ? Float(pitch) * turn : 0.375825
            #expect(abs((camera.pose.yaw - expectedYaw).wrapped) < 0.009)
            #expect(abs(camera.pose.pitch - expectedPitch) < 0.005)
        }
    }
    for (x, distance, reach, yaw, pitch) in samples {
        check(x, distance, reach, yaw, pitch)
    }
    // Move the final actor to 1 m and release its target slot.
    check(4096, 4096, 2410, -1938, 345, health: 0, delta: 6143)
    check(4096, 4096, 2410, -1938, 345, health: -1, delta: 1)
    check(4096, nil, 40960, -2021, 193, health: -1, delta: 1)
}

/// vcMakeFarWatchTgtPos of EUR view/vc_main.c, compiled at ae9ba34 with the
/// CHARA_FILE_INFOS table, for each kind in Combat Test that stands on
/// CameraAnchor_Character. Harry is at the origin and looks along Z in a wide
/// zone. combatRomperCamera covers JACK, who uses the floor, and combatIncubusCamera the boss that sets the height.
@Test(.needsDisc)
func combatCameraAnchors() throws {
    // Q12 distances around the cut at 6963 and the 10 m look-ahead limit,
    // with the reach for each. C took the exact root instead of the table.
    let distances = [0, 2000, 6960, 6976, 43824, 43936]
    let reaches: [Float] = [1638, 1638, 4086, 4096, 40861, 40960]
    // Q12 metres above Harry's floor on level ground, 9000 above it and 1500
    // below it, where the lower limit takes over at close range.
    let groaner: [(Float, [Float])] = [
        (0, [2864, 2864, 2864, 2864, 2864, 2864]), (9000, [11864, 11864, 11864, 11864, 11864, 11864]),
        (-1500, [2048, 1364, 1364, 1364, 1364, 1364]),
    ]
    let hanging: [(Float, [Float])] = [
        (0, [2448, 2448, 2448, 2448, 2448, 2448]), (9000, [11448, 11448, 11448, 11448, 11448, 11448]),
        (-1500, [2048, 1049, 948, 948, 948, 948]),
    ]
    let creeper: [(Float, [Float])] = [
        (0, [2048, 2048, 2048, 2048, 2048, 2048]), (9000, [11048, 11048, 11048, 11048, 11048, 11048]),
        (-1500, [2048, 1049, 548, 548, 548, 548]),
    ]
    let stalker: [(Float, [Float])] = [
        (0, [3264, 3264, 3264, 3264, 3264, 3264]), (9000, [12264, 12264, 12264, 12264, 12264, 12264]),
        (-1500, [2048, 1764, 1764, 1764, 1764, 1764]),
    ]

    let puppet: [(Float, [Float])] = [
        (0, [3680, 3680, 3680, 3680, 3680, 3680]), (9000, [12680, 12680, 12680, 12680, 12680, 12680]),
        (-1500, [2180, 2180, 2180, 2180, 2180, 2180]),
    ]

    let moth: [(Float, [Float])] = [
        (0, [9408, 9408, 9408, 9408, 9408, 9408]), (9000, [18408, 18408, 18408, 18408, 18408, 18408]),
        (-1500, [7908, 7908, 7908, 7908, 7908, 7908]),
    ]

    let cybil: [(Float, [Float])] = [
        (0, [5520, 5520, 5520, 5520, 5520, 5520]), (9000, [14520, 14520, 14520, 14520, 14520, 14520]),
        (-1500, [4020, 4020, 4020, 4020, 4020, 4020]),
    ]

    let harry = CameraSubject(position: .zero, yaw: 0, speed: 0, turnRate: 0, heading: 0)
    for opponents in CombatOpponents.allCases where ![.rompers, .incubus].contains(opponents) {
        let rows =
            switch opponents {
            // Rows 14, 20 and 21 of the table hold the lift of row 2.
            case .groaners, .wormheads, .splitHead, .twinfeeler, .bloodsuckers, .bloodPack, .fedBloodsuckers: groaner
            // Rows 6, 11 and 36 of the table hold the same lift.
            case .creepers, .larvalStalkers, .monsterIncubator: creeper
            case .stalkers, .mumblers: stalker
            case .nurses, .doctor: puppet
            case .floatstinger: moth
            case .monsterCybil: cybil
            default: hanging
            }
        let world = World(
            map: try TestDisc.map(opponents.location, loadStory: false), combatAssets: try TestDisc.combatAssets(),
            rules: CombatRules(difficulty: .normal, opponents: opponents))
        var scene = try #require(world.combat)

        // The scene hands the camera the height and the row of the real enemy.
        let player = try #require(world.visiblePlayer)
        let near = try #require(scene.cameraSubject(player, turnRate: 0, elapsed: 164).enemy)
        let nearest = scene.enemies[near.slot]
        #expect(near.height == Int((nearest.position.y * 4096).rounded()))
        #expect(near.lift == nearest.cameraAnchor.lift)

        for enemy in scene.enemies {
            #expect(enemy.cameraAnchor.floor == nil)
            for (height, expected) in rows {
                for (i, distance) in distances.enumerated() {
                    var tracker = CameraEnemy.Tracker()
                    let seen = tracker.update(center: .zero, elapsed: 164, aimedAt: nil, count: 1) { _ in
                        CameraEnemy.Actor(
                            position: SIMD3<Float>(Float(distance), height, 0) / 4096, health: 1, knockedDown: false,
                            anchor: enemy.cameraAnchor)
                    }
                    let at = try #require(seen).farWatch(from: harry, size: .wide) * 4096
                    #expect(at.y == expected[i] && abs(at.z) == reaches[i], "\(opponents) \(height) \(distance)")
                }
            }
        }
    }
}

/// CameraAnchor_Camera in vcMakeFarWatchTgtPos, row 22 of CHARA_FILE_INFOS. The height comes from
/// Vc_LookAtPositionYSet alone, wherever the boss is, and near it the camera still looks up to `lim_y`.
@Test(.needsDisc)
func combatIncubusCamera() throws {
    let world = World(
        map: try TestDisc.map(.nowhere, loadStory: false), combatAssets: try TestDisc.combatAssets(),
        rules: CombatRules(difficulty: .normal, opponents: .incubus))
    let boss = try #require(world.combat?.enemies.first as? Incubus)
    #expect(boss.cameraAnchor == CameraAnchor(lift: 0, floor: boss.lookHeight))

    let harry = CameraSubject(position: .zero, yaw: 0, speed: 0, turnRate: 0, heading: 0)
    // Native Q12 heights, then those at 0, 2000, 6976 and 43824. C took the exact root instead of the table.
    let rows: [(Int, [Float])] = [(-8, [2048, 1049, 8, 8]), (-6000, [6000, 6000, 6000, 6000])]
    for (look, expected) in rows {
        for (index, distance) in [0, 2000, 6976, 43824].enumerated() {
            for height in [Float(0), 9000] {
                var tracker = CameraEnemy.Tracker()
                let enemy = tracker.update(center: .zero, elapsed: 164, aimedAt: nil, count: 1) { _ in
                    CameraEnemy.Actor(
                        position: SIMD3<Float>(Float(distance), height, 0) / 4096, health: 1, knockedDown: false,
                        anchor: CameraAnchor(lift: 0, floor: look))
                }
                let at = try #require(enemy).farWatch(from: harry, size: .wide) * 4096
                #expect(at.y == expected[index], "\(look) \(height) \(distance)")
            }
        }
    }
}
