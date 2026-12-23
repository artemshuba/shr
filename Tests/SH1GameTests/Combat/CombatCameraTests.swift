import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR vc_main.c 365–396 and 871–961. Two Groaners in slot
// order at X 1 and 2. Carry deathTimer across both 0 and -1 health.
@Test func combatCameraChoice() {
    var actors = [
        CameraEnemy.Actor(position: [1, 0, 0], health: 1, knockedDown: false),
        CameraEnemy.Actor(position: [2, 0, 0], health: 1, knockedDown: false),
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
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCameraRoads() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let map = try Library(url: URL(fileURLWithPath: path)).map(.opening, loadStory: false)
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
        (61440, nil, 40960, -2021, 193), (61439, 61424, 40960, -2021, 193),
        (16385, 16384, 13517, -1989, 197), (16384, 16384, 13517, -1989, 197),
        (16383, 16383, 13516, -1989, 197), (12288, 12288, 9421, -1977, 235),
        (8193, 8193, 5326, -1958, 290), (8192, 8192, 5325, -1958, 290), (8191, 8191, 5324, -1958, 290),
        (6963, 6963, 4096, -1951, 311), (6962, 6962, 4096, -1951, 311),
        (4096, 4096, 2410, -1938, 345), (0, 0, 1638, -1931, 363),
    ]
    func check(
        _ x: Int, _ distance: Int?, _ reach: Int, _ yaw: Int, _ pitch: Int,
        health: Int = 1, delta: Int = 164
    ) {
        subject.enemy = tracker.update(center: subject.center, elapsed: delta, aimedAt: nil, count: 1) { _ in
            .init(position: start + [Float(x) / 4096, 0, 0], health: health, knockedDown: false)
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
