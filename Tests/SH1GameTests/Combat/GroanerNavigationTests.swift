import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR. Isolated Groaner_ControlWalkForward, ControlRunForward,
// Control4, sharedFunc_800E384C_2_s00, los.c 14–208 and func_80070360.
// Seed 1514, vCount 634, normals as in combatGroanerLeap. Movement
// passed through on a flat floor. Independent analytic segment and
// cylinder queries stand in for the ray calls, away from tangencies.
// The street-ray tests separately exercise Q8 and one-sided edges.
// Each row holds tick, flags 5/7/8/10, heading, timer, memory X/Z,
// control, rotation, speed, animation status, key, next draw and X/Z.
@Test func combatGroanerNavigation() throws {
    let traces: [[[Int]]] = [
        [  // Right angle
            [1, 1056, 876, -2757, 0, 32768, 2, 123, 1558, 33, 363, 10647, 11, 60],
            [2, 1056, 876, -2593, 0, 32768, 2, 246, 3116, 33, 363, 21776, 56, 175],
            [3, 1056, 876, -2429, 0, 32768, 2, 369, 4674, 33, 363, 5486, 156, 332],
            [4, 1056, 876, -2265, 0, 32768, 2, 492, 6232, 33, 364, 24387, 326, 513],
            [5, 1056, 876, -2101, 0, 32768, 2, 615, 7790, 33, 364, 14910, 577, 695],
        ],
        [  // Moving dog
            [1, 1056, 398, -2757, 0, 32768, 2, 123, 1558, 33, 363, 10647, 11, 60],
            [2, 1056, 398, -2593, 0, 32768, 2, 246, 3116, 33, 363, 21776, 56, 175],
            [3, 1056, 398, -2429, 0, 32768, 2, 369, 4674, 33, 363, 5486, 156, 332],
            [4, 1056, 398, -2265, 0, 32768, 2, 398, 6232, 33, 364, 24387, 298, 536],
            [5, 1056, 398, -2101, 0, 32768, 2, 398, 7790, 33, 364, 14910, 476, 790],
        ],
        [  // Blocked on all sides
            [1, 1056, 4096, -2607, 0, 32768, 2, 0, 1558, 33, 363, 27061, 0, 62],
            [2, 1056, 4096, -2443, 0, 32768, 2, 0, 3116, 33, 363, 15157, 0, 186],
            [3, 1056, 4096, -2279, 0, 32768, 2, 0, 4674, 33, 363, 7613, 0, 373],
        ],
        [  // Cover, shot, loss of sight and re-entry
            [1, 1184, 0, 0, 0, 20480, 2, 0, 984, 32, 363, 19794, 0, 39],
            [2, 1056, 534, -2050, 0, 20480, 2, 123, 2542, 33, 363, 14434, 18, 138],
            [3, 1184, 534, -1886, 512, 20480, 2, 246, 4100, 33, 363, 21776, 78, 290],
            [4, 1056, 534, -1722, 512, 20480, 2, 369, 5658, 33, 363, 5486, 199, 480],
            [5, 1184, 27, -1558, 1024, 20480, 2, 246, 7216, 33, 363, 11948, 305, 747],
            [6, 32, 27, -1394, 1024, 20480, 1, 123, 8774, 34, 363, 24387, 370, 1091],
            [7, 160, 27, -1394, 305, 17475, 1, 123, 7790, 34, 363, 31955, 428, 1396],
            [11, 160, 27, -1394, 305, 17475, 1, 123, 3854, 34, 363, 20165, 586, 2231],
            [12, 160, 27, -1394, 305, 17475, 1, 123, 2870, 34, 371, 21867, 607, 2342],
            [17, 160, 27, -1394, 305, 17475, 1, 123, 2048, 34, 371, 7613, 682, 2742],
            [18, 160, 27, -1394, 305, 17475, 1, 123, 2048, 35, 371, 32198, 697, 2822],
            [19, 1184, 27, -1394, 305, 17475, 2, 123, 2048, 32, 363, 26426, 712, 2902],
            [20, 1184, -18, -1230, 305, 17475, 2, 0, 3606, 33, 363, 15099, 712, 3046],
            [25, 1184, -18, -410, 305, 17475, 2, -18, 11396, 33, 365, 8658, 664, 4696],
        ],
        [  // Circle and return to pursuit
            [1, 1184, 0, 0, 0, 4096, 4, 0, 1558, 33, 363, 19794, 0, 62],
            [2, 1440, -1923, -2757, 0, 4096, 4, -82, 3116, 33, 363, 10647, -16, 185],
            [3, 1440, -1923, -2593, 0, 24761, 4, -164, 4674, 33, 363, 27215, -63, 366],
            [4, 1184, -1923, -2429, 0, 24761, 2, -246, 6232, 33, 363, 26713, -155, 597],
            [5, 1184, 4, -2265, 0, 24761, 2, -123, 7790, 33, 364, 24660, -214, 902],
            [6, 1184, 6, -2101, 0, 24761, 2, 0, 9348, 33, 364, 5486, -214, 1276],
            [7, 1184, 6, -1937, 0, 24761, 2, 6, 10906, 33, 365, 18696, -210, 1712],
            [8, 1184, 6, -1773, 0, 24761, 2, 6, 12464, 33, 366, 28748, -206, 2211],
        ],
    ]
    func wall(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> StreetBarrier {
        StreetBarrier(start: a, end: b, radius: 0, height: 2)
    }
    let clear = try combatStreet()
    let corner = try combatStreet(walls: [wall([-1, -0.5], [0.4, -0.5]), wall([-1, -0.5], [-1, 0.8])])
    let r: Float = 0.34375
    let box = try combatStreet(walls: [
        wall([-r, -r], [r, -r]), wall([r, -r], [r, r]),
        wall([r, r], [-r, r]), wall([-r, r], [-r, -r]),
    ])
    let time = CombatStep(vCount: 634)
    for (route, rows) in traces.enumerated() {
        let patrol = route == 3
        var dog = Groaner(
            .zero, collision: clear, stats: .init(healthQ12: 210 * 4096, speedQ12: 4096),
            spawn: patrol ? .patrol : .practice)
        var player: SIMD3<Float> = [0, 0, patrol ? -5 : route == 4 ? -1 : -8]
        var random = CombatRandom()
        if !patrol {
            dog.advance(time, towards: player, awake: true, canAttack: true, collision: clear, random: &random)
        }
        let count = try #require(rows.last?.first)
        for tick in 1...count {
            let covered = route == 0 || (patrol && (2...4).contains(tick))
            let street = covered ? corner : route == 2 ? box : clear
            if patrol {
                if (2...5).contains(tick) { player.x = Float(tick - 1) / 16 }
                if tick == 6 { player = dog.position - [0, 0, 13] }
                if tick == 7 { player.z = dog.position.z - 4 }
            }
            if route == 4 && tick == 3 { player.z = dog.position.z - 6 }
            let actors =
                route == 1
                ? [
                    ActorCylinder(
                        point: [Float(tick - 1) * 0.3125, -0.5],
                        bottom: 0, top: 0.75, radius: 0.21875)
                ] : []
            dog.advance(
                time, towards: player, awake: true, canAttack: route != 4, collision: street,
                random: &random, actors: actors, noise: patrol && tick == 3 ? 200 : 0)
            guard let expected = rows.first(where: { $0[0] == tick }) else { continue }
            let nav = dog.navigation
            var probe = random
            let flags =
                (nav.tracksPlayer ? 32 : 0) | (nav.detecting ? 128 : 0)
                | (nav.circling ? 256 : 0) | (nav.running ? 1024 : 0)
            let status = dog.playback.motion.rawValue * 2 + (dog.playback.linking ? 0 : 1)
            let actual = [
                tick, flags, nav.bearing, nav.timer, Int(nav.target.x * 4096), Int(-nav.target.y * 4096),
                dog.control?.rawValue ?? 0, dog.movement.yaw, dog.movement.speed, status, dog.playback.key,
                probe.rand16(), Int(dog.position.x * 4096), Int(-dog.position.z * 4096),
            ]
            #expect(actual == expected, "route \(route) update \(tick)")
            if patrol { #expect(dog.hasDetectedPlayer) }
        }
    }
}

// Groaner_ControlRunForward 560–614. The first draw divisible by
// 128 from seed 1514 is 71. Beyond 12 m the random test short-circuits.
@Test func combatGroanerDetectionBounds() {
    var before = CombatRandom()
    for _ in 1...70 { _ = before.rand16() }
    var after = before
    #expect(after.rand16() & 127 == 0)
    let nav = GroanerNavigation()
    for distance in [383, 384, 385, 767, 768, 769] {
        for lucky in [false, true] {
            var stream = lucky ? before : CombatRandom()
            var expected = stream
            let next = nav.next(
                distance: distance * 64, angle: 0, height: 0, wall: true,
                canAttack: true, random: &stream)
            let patrol = distance > 768 || (lucky && distance > 384)
            #expect(next == (patrol ? .patrol : nil))
            if distance <= 768 { _ = expected.rand16() }
            #expect(stream.rand16() == expected.rand16())
        }
    }
    // Jump eligibility excludes exactly Q12_ANGLE(30) or Q12(0.8).
    for angle in [-341, -340, 340, 341] {
        for height in [-3276, -3275, 3275, 3276] {
            var stream = CombatRandom()
            let next = nav.next(
                distance: 5504, angle: angle, height: height, wall: false,
                canAttack: true, random: &stream)
            #expect((next == .windup) == (abs(height) < 3276 && abs(angle) < 341))
        }
    }
    // Control4 838–870. Q12 outputs before, at and after each threshold.
    for (t, p) in [(24575, 0), (24576, 0), (24577, 1024), (30719, 3327), (30720, 3328), (30721, 2048)] {
        #expect(GroanerNavigation.chaseChance(elapsed: t, distance: 0) == p)
    }
    for (d, p) in [(14335, 0), (14336, 0), (14337, 1024), (21503, 4159), (21504, 4160), (21505, 2048)] {
        #expect(GroanerNavigation.chaseChance(elapsed: 0, distance: d) == p)
    }
}

@Test func combatSightLayers() throws {
    // ray.c 467–519 and 558–585. An X edge in a single cell, from
    // (0,-512,256) to (512,-512,256). Positive Z gives nonnegative
    // NCLIP, so side 0 rejects that direction. Reversing tests side 1.
    func grid(_ a: UInt8, _ b: UInt8, material: UInt8) throws -> TownCollision {
        let h = 0x54
        var data = Data(count: h + 128)
        func write(_ p: Int, _ value: Int) {
            data[h + p] = UInt8(truncatingIfNeeded: value)
            data[h + p + 1] = UInt8(truncatingIfNeeded: value >> 8)
        }
        data[h + 8] = 2
        data[h + 9] = 1
        data[h + 10] = 1
        write(12, 48)
        write(16, 60)
        write(20, 72)
        write(28, 512)
        data[h + 30] = 1
        data[h + 31] = 1
        write(32, 84)
        write(36, 1)
        write(40, 92)
        write(50, -512)
        write(52, 256)
        write(54, 512)
        write(56, -512)
        write(58, 256)
        data[h + 66] = material
        data[h + 79] = 1
        data[h + 80] = a
        data[h + 81] = b
        write(88, 1)
        let g = try IPDRayGrid(data)
        return TownCollision(
            map: MapScene(
                opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: [],
                rayGrids: [g], foliage: nil, location: .opening, batches: [], instances: 0))
    }
    for sides in 0...3 {
        for material: UInt8 in [0, 1, 12] {
            let street = try grid(sides & 1 == 0 ? 255 : 0, sides & 2 == 0 ? 255 : 0, material: material)
            for forward in [true, false] {
                let origin = SIMD3<Float>(1, 0, forward ? -0.25 : -1.75)
                let delta = SIMD2<Float>(0, forward ? -1.5 : 1.5)
                let trace = PursuitTrace(origin: origin, collision: street, actors: [])
                let player = origin + [0, 0, delta.y]
                #expect(trace.wallToPlayer(delta) == (sides & (forward ? 1 : 2) == 0))
                #expect(trace.sightBlocked(to: player, eyeHeight: 0.5) == (sides != 0 && material == 1))
            }
        }
    }
    // A knee-high rail blocks the ground probe. Sight clears it.
    // A tall wall blocks both. A closer dog hides the wall from
    // ground probes while its smaller, offset hit box misses the sight ray.
    for height: Float in [0.25, 3] {
        let street = try combatStreet(walls: [StreetBarrier(start: [-2, -1], end: [2, -1], radius: 0, height: height)])
        let trace = PursuitTrace(origin: .zero, collision: street, actors: [])
        #expect(trace.wallToPlayer([0, -3]))
        #expect(trace.sightBlocked(to: [0, 0, -3], eyeHeight: 0.5) == (height == 3))
        let dog = ActorCylinder(
            point: [0, -0.5], bottom: 0, top: 0.8, radius: 0.25,
            inner: aimBody([0.3, 0.6, -0.5]))
        let moving = PursuitTrace(origin: .zero, collision: street, actors: [dog])
        #expect(!moving.wallToPlayer([0, -3]))
        #expect(moving.sightBlocked(to: [0, 0, -3], eyeHeight: 0.5) == (height == 3))
        var dormant = GroanerNavigation(tracksPlayer: false)
        dormant.sense(player: [0, 0, -3], distance: 12288, angle: 0, noise: 200, eye: 0.5, trace: moving)
        #expect(dormant.detecting && dormant.target == .zero)
    }
}

// One 4 m cell. Two-sided wall at X=128, post (640,512) of radius 64
// and one grass plane at Y=-16. All IPD coordinates here are Q8.
private func contactStreet() throws -> TownCollision {
    var data = Data(count: 0x54 + 112)
    func words(_ start: Int, _ values: [Int]) {
        for (i, v) in values.enumerated() {
            data[0x54 + start + 2 * i] = UInt8(truncatingIfNeeded: v)
            data[0x54 + start + 2 * i + 1] = UInt8(truncatingIfNeeded: v >> 8)
        }
    }
    words(8, [258, 257, 48, 0, 60, 0, 72, 0, 82, 0, 1024, 257, 92, 0, 2, 1, 100, 0, 102, 0])
    words(48, [128, -512, 1024, 128, -512, 0])
    words(60, [0, -16, 0, 3, 0, 0])
    words(72, [0, 4096, 1024, 256, 65535])
    words(82, [6, 640, -384, 512, 64])
    words(92, [0, 0, 2, 1, 256])
    let grid = try IPDRayGrid(data)
    return TownCollision(
        map: MapScene(
            opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: grid.barriers,
            rayGrids: [grid], foliage: nil, location: .opening, batches: [], instances: 0))
}

// ae9ba34 EUR collision.c:534–690. Isolated func_8006A4A8 using
// s_CharaCollisionRecord, state 3, map trigger only, no ceiling triggers.
// GTE MAC12 sign-extends the high half of the negated packed word.
// The reference had a rounded sine and atan2 and a truncated root. The last
// row is from SHR with the tables of the SDK, which move no earlier one.
// Each row applies Harry, dog 0, dog 1 in order. Units are Q12.
@Test func combatPinnedActors() throws {
    let street = try contactStreet()
    var positions: [SIMD2<Int>] = [[3328, 8192], [4880, 7408], [4944, 8976]]
    let inputs: [SIMD3<Int>] = [[256, 0, 300], [-208, 0, 112], [-208, 0, -112]]
    let expected: [[SIMD2<Int>]] = [
        [[0, 0], [199, -102], [143, 67]],
        [[-31, 114], [-105, 45], [36, -5]],
        [[8, 50], [-20, -11], [-5, -28]],
        [[-6, 40], [-23, -15], [55, -15]],
    ]
    func body(_ i: Int) -> ActorCylinder {
        let p = positions[i]
        return ActorCylinder(
            point: SIMD2<Float>(Float(p.x), -Float(p.y)) / 4096,
            bottom: 256.0 / 4096, top: (256 + (i == 0 ? 6553.0 : 2944.0)) / 4096,
            radius: (i == 0 ? 1228.0 : 704.0) / 4096)
    }
    for row in expected {
        for i in positions.indices {
            let other = [1, 2, 0].filter { $0 != i }.map(body)
            let result = street.sweep(body(i), offset: inputs[i], actors: other)
            let offset = SIMD2(result.offset.x, result.offset.z)
            #expect(offset == row[i])
            #expect(result.blocked && result.height == -256 && result.material == 3)
            positions[i] &+= offset
        }
    }
}

// Same reference. The moving actor clears a 576-unit prone cylinder by
// one unit, then touches and crosses its top after the 81-unit Y bias.
@Test func combatCrossingLeap() throws {
    let street = try contactStreet()
    let down = ActorCylinder(
        point: [380.0 / 256, -489.0 / 256], bottom: 256.0 / 4096, top: 832.0 / 4096, radius: 704.0 / 4096)
    for (y, x, z) in [(-752, 720, 60), (-751, 248, 148), (-750, 248, 148)] {
        let body = ActorCylinder.harry([248.0 / 256, -Float(y) / 4096, -2])
        let result = street.sweep(body, offset: [720, 128, 60], actors: [down])
        #expect(result.offset == SIMD3(x, 128, z))
        #expect(result.blocked == (y >= -751))
        #expect(result.height == -256)
    }
    // Reverse the roles. The leaping dog crosses Harry's quantized
    // top (-426 Q8). Vertical overlap uses the incoming position.
    let harry = ActorCylinder.harry([316.0 / 256, 256.0 / 4096, -2])
    for (y, x, z) in [(-6736, 500, 44), (-6735, 296, -2), (-6734, 296, -2)] {
        let bottom = -Float(y) / 4096
        let jumper = ActorCylinder(
            point: [180.0 / 256, -483.0 / 256], bottom: bottom, top: bottom + 2944.0 / 4096,
            radius: 704.0 / 4096)
        let r = street.sweep(jumper, offset: [500, 40, 44], actors: [harry])
        #expect(r.offset == SIMD3(x, 40, z))
        #expect(r.blocked == (y >= -6735))
        #expect(r.height == -256)
    }
    for (x, dx, dz, stepX, stepZ, height) in [
        (238, -820, 580, -521, 580, -256), (470, 880, 380, 492, 413, -256),
        (560, 0, 0, -256, 0, -256), (640, 0, 0, 0, 0, -6144),
    ] {
        let body = ActorCylinder.harry([Float(x) / 256, 256.0 / 4096, -2])
        let result = street.sweep(body, offset: [dx, 0, dz], actors: [])
        #expect(result.offset == SIMD3(stepX, 0, stepZ))
        #expect(result.height == height)
        #expect(result.material == (height == -256 ? 3 : 6))
    }
}

// Same C routines with the PAL THRFF03 IPD cell, cylinder 2,
// driveway slope and concrete / grass split at edge 15.
@Test(.needsDisc)
func combatStreetSurfaces() throws {
    let street = TownCollision(map: try TestDisc.map(.opening, loadStory: false))
    for z in 37119...37122 {
        let body = ActorCylinder.harry([-2427.0 / 256, 608.0 / 4096, -Float(z) / 256])
        let r = street.sweep(body, offset: [0, 8, 128], actors: [])
        #expect(r.height == -608 && r.material == (z > 37120 ? 3 : 1))
        #expect(r.offset == SIMD3(0, 8, 128))
        let floor = street.streetSurface([-2427 * 16, z * 16])
        #expect(floor.height == r.height && floor.material == r.material)
    }
    let slope = street.sweep(.harry([-2060.0 / 256, 0, -37080.0 / 256]), offset: [160, 8, 0], actors: [])
    #expect(slope.offset == SIMD3(88, 8, 0))
    #expect(slope.height == -352 && slope.material == 1)
    for (z, dx, dz) in [(37380, 30, 160), (37390, 30, 144), (37400, 24, -49), (37410, 22, -193), (37420, 20, -257)] {
        let body = ActorCylinder.harry([-2427.0 / 256, 608.0 / 4096, -Float(z) / 256])
        let r = street.sweep(body, offset: [30, 8, 160], actors: [])
        #expect(r.offset == SIMD3(dx, 8, dz))
        #expect(r.height == -608 && r.material == 3)
    }

    // Monster Cybil slides off her horse with a radius below zero, and nothing stops her then.
    let slider = ActorCylinder(point: [-2427.0 / 256, -37400.0 / 256], bottom: 0, top: 1, radius: -0.5)
    #expect(street.sweep(slider, offset: [30, 8, 160], actors: []).offset == SIMD3(30, 8, 160))
}
