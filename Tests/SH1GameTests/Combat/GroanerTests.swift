import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR Groaner_CollisionUpdate, isolated with both setters
// recording pointer offsets / 20, no rotation. Each span lists the
// initial row, the second index on its terminal key, and runs of
// repeated first indices. Overrides record non-successor second indices.
// Iteration bounds come directly from PAL MAP2_S00 +0x254f8.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatGroanerRows() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let map = try Library(url: URL(fileURLWithPath: path)).file("VIN/MAP2_S00.BIN")
    let table = try GroanerCollision(map)
    typealias Rows = GroanerCollision.Rows
    let spans: [(Int, Int, [Int: Int])] = [
        (257, 273, [:]), (67, 83, [73: 2]), (120, 156, [134: 2, 154: 2]), (217, 217, [217: 2, 222: 4]),
        (273, 287, [285: 2, 286: 2]), (85, 101, [92: 2]), (156, 186, [183: 2]),
        (229, 229, [229: 2, 230: 4, 233: 2, 234: 8, 235: 2, 236: 2, 237: 4]),
        (51, 51, [51: 5, 52: 7, 53: 4]), (0, 30, [:]),
        (287, 300, [287: 2, 294: 2, 297: 2, 298: 4, 299: 2]), (104, 120, [109: 2]), (188, 217, [215: 2]),
        (238, 238, [238: 2, 239: 2, 240: 2, 244: 2, 246: 4, 250: 2]),
        (30, 43, [32: 2, 37: 2, 39: 3]), (43, 43, [:]), (54, 54, [57: 6, 58: 3, 59: 2, 60: 2, 61: 6, 63: 2]),
        (272, 272, [272: 2]), (286, 286, [286: 2]), (300, 300, [300: 2]),
    ]
    let overrides = [35: 82, 76: 155, 109: 286, 317: 216, 328: 242, 329: 243, 330: 244, 331: 245]
    var activeCount = 0, linkCount = 0, seen = Set<Int>()
    func expand(_ index: Int, _ count: Int) -> [Int] {
        let (base, _, runs) = spans[index - 1]
        var result: [Int] = []
        var row = base
        while result.count < count {
            result += Array(repeating: row, count: runs[row] ?? 1)
            row += 1
        }
        return result
    }
    func check(_ actual: Rows?, _ first: Int, _ second: Int, _ alpha: Int) throws {
        if first < 0 {
            #expect(actual == nil)
            return
        }
        let rows = try #require(actual)
        #expect(rows.first == first && rows.second == second && rows.alpha == alpha)
        seen.insert(first)
        seen.insert(second)
        // Collision_CharaCollisionSet 48–76. Interpolate signed shorts
        // before Y conversion. A negative odd midpoint rounds down.
        let shape = table.shape(rows)
        let values = [
            -shape.top, -shape.floor, -shape.bottom, -shape.aim, shape.outerRadius, shape.radius,
            shape.offset.x, shape.offset.y, shape.cylinder.x, shape.cylinder.y,
        ]
        let result = values.map { Int($0 * 4096) }
        let expected = (0..<10).map { field -> Int in
            let a = map.i16(0x25838 + 20 * first + field * 2)
            let b = map.i16(0x25838 + 20 * second + field * 2)
            return a + Int(floor(Double(b - a) * Double(alpha) / 4096))
        }
        #expect(result == expected)
    }
    for motion in GroanerMotion.allCases {
        let index = motion.rawValue
        let p = 0x254f8 + 32 * index
        let keys = map.u16(p + 28)...map.u16(p + 30)
        let span = [21: 1, 22: 5, 23: 11][index] ?? index
        let first = expand(span, keys.count)
        for (i, key) in keys.enumerated() {
            let second = i + 1 == keys.count ? spans[span - 1].1 : overrides[key] ?? first[i + 1]
            for t in [0, 2048, 4095] {
                try check(Rows.sample(motion, key: key, fraction: t), first[i], second, t)
            }
            activeCount += 1
        }
        let links: [(Int, Int, Int)]
        switch span {
        case 1, 5, 11:
            let sources = [1: (4, 16), 5: (8, 26), 11: (14, 27)]
            let (source, count) = try #require(sources[span])
            links = expand(source, count).enumerated().map { ($0.offset, $0.element, first[0]) }
        case 9:
            links = [(5, 82, 51), (13, 100, 51), (25, 119, 51), (100, -1, -1)]
        case 10:
            links = [(0, 42, 0)]
        case 17:
            links = expand(9, 16).enumerated().map { ($0.offset, $0.element, 54) } + [(100, 54, 54)]
        default:
            let row = index == 13 ? 186 : first[0]
            links = [(0, row, row)]
        }
        for (relative, a, b) in links {
            for t in [0, 2048, 4095] {
                try check(Rows.link(motion, relative: relative, alpha: t), a, b, t)
            }
            linkCount += 1
        }
    }
    #expect(activeCount == 433 && linkCount == 174)
    #expect(Set(0...300).subtracting(seen) == [65, 66, 84, 102, 103, 187])
}

// MAP2_S00 sharedFunc_800E384C_2_s00. Decode the loaded high/low
// address and the indirect call at +0x1a364 on the player's PAL disc.
// Offsets are relative to the overlay base, independent of symbol names.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatGroanerDispatch() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let map = try Library(url: URL(fileURLWithPath: path)).file("VIN/MAP2_S00.BIN")
    try map.check(0, 0x25820)
    let table = (map.u16(0x1a344) << 16) + map.i16(0x1a350) - MapEvent.overlayBase
    try #require(table == 0x257f8)
    #expect(map.u16(0x1a346) == 0x3c02 && map.u16(0x1a352) == 0x2442)  // lui / addiu v0
    #expect(map.u32(0x1a34c) == 0x92030002)  // unsigned control byte at +2
    #expect(map.u32(0x1a354) == 0x00031880 && map.u32(0x1a358) == 0x00621821)  // index * 4 + base
    #expect(map.u32(0x1a35c) == 0x8c620000 && map.u32(0x1a364) == 0x0040f809)  // lw / jalr
    let controls: [(Groaner.Control, Int)] = [
        (.walk, 0x1a380), (.run, 0x1a83c), (.jump, 0x1b1d8), (.circle, 0x1b82c), (.recoil, 0x1bef4),
        (.stunFront, 0x1bf58), (.stunRight, 0x1bf58), (.stunLeft, 0x1bf58), (.death, 0x1c2d8),
    ]
    #expect(map.u32(table) == 0)
    #expect(Groaner.Control.allCases == controls.map { $0.0 })
    for (control, offset) in controls {
        let target = map.u32(table + 4 * control.rawValue) - MapEvent.overlayBase
        #expect(target == offset)
    }
}

// ae9ba34 EUR controls 1–9. No terrain, flag 134 clear, Normal.
// Timings from isolated Anim_PlayOnce / BlendLinear on the PAL rows.
// The custom idle wait does not dispatch the null slot.
@Test func combatGroanerControlTransitions() {
    let collision = RangeFixture(distance: 1).collision
    let stats = GroanerStats(healthQ12: 210 * 4096, speedQ12: 4096)
    var dog = Groaner(.zero, collision: collision, stats: stats, spawn: .patrol)
    #expect(dog.control == .walk && dog.sample.frame == 371 && dog.playback.rows.first == 54)
    var time = NativeSteps(), random = CombatRandom()
    func step(_ distance: Float) {
        dog.advance(
            time.next(), towards: [0, 0, -distance], awake: true, canAttack: true,
            collision: collision, random: &random)
    }
    step(2)
    #expect(dog.control == .run && dog.sample.next == 363)
    dog = Groaner(.zero, collision: collision, stats: stats)
    time = NativeSteps()
    #expect(dog.control == nil)
    step(1)
    #expect(dog.control == .run)
    step(1)
    #expect(dog.control == .jump && dog.playback.motion == .windup)
    for _ in 3...175 { step(1) }
    #expect(dog.control == .jump && dog.playback.key == 242 && dog.attacking)
    step(1)
    #expect(dog.control == .jump && dog.playback.motion == .run && dog.playback.linking)
    step(1)
    #expect(dog.control == .circle && !dog.attacking && !dog.playback.linking)

    for (angle, control) in [
        (Float.pi, Groaner.Control.stunFront), (-Float.pi / 2, .stunRight), (Float.pi / 2, .stunLeft),
    ] {
        dog = Groaner(.zero, collision: collision, stats: stats)
        dog.hit(damageQ12: 210 * 4096, heading: angle)
        #expect(dog.control == control)
        for _ in 0..<160 where dog.control == control { step(2) }
        #expect(dog.control == .death && dog.healthQ12 == 0)
        step(2)
        #expect(dog.control == .death && dog.healthQ12 == -1)
    }

    // Front recoil ends at 91. Idle blend from row 82 to 51 until t=151.
    // With no other RNG consumers, seed 1514 yields its first multiple
    // of eight on draw 22. Controller polls 32...53 end on t=255.
    dog = Groaner(.zero, collision: collision, stats: stats)
    random = CombatRandom()
    time = NativeSteps()
    dog.hit(damageQ12: 60 * 4096, heading: .pi)
    for _ in 1...90 { step(15) }
    #expect(dog.playback.motion == .recoilFront && dog.control == .recoil)
    step(15)
    #expect(dog.playback.rows.first == 82 && dog.playback.rows.second == 51)
    for _ in 92...150 { step(15) }
    #expect(dog.playback.linking && dog.playback.motion == .idle)
    step(15)
    #expect(!dog.playback.linking && dog.playback.key == 191)
    for _ in 152...254 { step(15) }
    #expect(dog.control == .recoil)
    step(15)
    #expect(dog.control == .walk && dog.playback.rows.second == 54)
    step(15)
    #expect(dog.control == .walk && dog.playback.linking)
}

// ae9ba34 EUR. Groaner_ControlJumpAttack, sharedFunc_800E5AA4_2_s00,
// Chara_MovementUpdate1, Anim_BlendLinear / Anim_PlayOnce and
// Groaner_CollisionUpdate in isolation. MAP2_S00 +254f8 and +25838.
// Collision_WallDetect passes the requested delta through to a flat
// floor or a 512-unit step at Z=2048. No other actors push the dog.
// Native 34/35 deltas, gravity 335. Rounded host sin, cos, atan2 and
// integer sqrt stubs. Start windup at update 2, Z=2, speed 323.
// Input key, post-move XYZ, speed, fall speed, yaw and movement heading.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatGroanerLeap() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let rig = CombatRig(assets)
    let checkpoints: [Int: [Int]] = [
        41: [361, 0, 0, 2, 0, 0, 0, 0],
        42: [362, 0, -110, 43, 5034, -13140, 0, 0],
        47: [214, 0, -619, 250, 5034, -11465, 0, 0],
        63: [217, 0, -1966, 910, 5034, -8793, 0, 0],
        88: [221, 0, -3358, 1941, 5034, -4618, 0, 0],
        89: [222, 0, -3393, 1982, 5024, -4116, 0, 0, 252, -6634, 2710],
        93: [223, 0, -3490, 2147, 4984, -2108, 0, 6, 450, -6748, 2843],
        97: [223, 3, -3520, 2307, 4944, -100, 0, 30, 517, -6795, 2938],
        98: [223, 5, -3517, 2348, 4934, 402, 0, 36, 534, -6796, 2962],
        99: [224, 7, -3510, 2387, 4924, 904, 0, 42],
        137: [233, 339, -140, 3794, 4544, 19980, 0, 270],
        138: [233, 354, 0, 3827, 4534, 0, 0, 276],
        139: [233, 369, 0, 3860, 4524, 0, 0, 282],
        176: [242, 1033, 0, 4841, 3310, 0, 0, 504],
        177: [243, 1052, 0, 4860, 3310, 0, 512, 512],
        1042: [362, 0, -120, 43, 5034, -14343, 0, 0],
        1088: [221, 0, -3827, 1941, 5034, -5821, 0, 0],
        1089: [222, 0, -3872, 1982, 5024, -5319, 0, 0, 252, -7103, 2710],
        1093: [223, 0, -4010, 2147, 4984, -3311, 0, 6, 450, -7258, 2843],
        1098: [223, 5, -4087, 2348, 4934, -801, 0, 36, 534, -7356, 2962],
        1099: [224, 7, -4090, 2387, 4924, -299, 0, 42],
        1100: [224, 9, -4089, 2426, 4914, 203, 0, 48],
        1140: [233, 384, -610, 3893, 4514, 20283, 0, 288],
        1141: [234, 400, -512, 3926, 4504, 0, 0, 294],
        1142: [234, 416, -512, 3959, 4494, 0, 0, 300],
        1177: [243, 1052, -512, 4860, 3310, 0, 512, 512],
        2041: [361, 0, 0, 2, 0, 0, 0, 0],
        2042: [362, 0, -110, 43, 5034, -13140, 0, 0],
        2047: [214, 0, -619, 250, 5034, -11465, 0, 0],
        2063: [217, 18, -1966, 900, 5034, -8793, 60, 60],
        2088: [221, 218, -3358, 1893, 5034, -4618, 212, 212],
        2089: [222, 231, -3393, 1931, 5024, -4116, 219, 219, 702, -6634, 2541],
        2093: [223, 288, -3490, 2084, 4984, -2108, 240, 246, 958, -6748, 2571],
        2097: [223, 350, -3520, 2232, 4944, -100, 240, 270, 1056, -6795, 2635],
        2098: [223, 367, -3517, 2270, 4934, 402, 240, 276, 1081, -6796, 2652],
        2099: [224, 383, -3510, 2306, 4924, 904, 240, 282],
        2137: [233, 1208, -140, 3490, 4544, 19980, 240, 510],
        2138: [233, 1234, 0, 3515, 4534, 0, 240, 516],
        2139: [233, 1260, 0, 3540, 4524, 0, 240, 522],
        2176: [242, 2240, 0, 4211, 3310, 0, 240, 744],
        2177: [243, 2264, 0, 4221, 3310, 0, 752, 752],
    ]
    for route in 0...2 {
        let curb: Float = route == 1 ? 0.125 : 0
        let street = try combatStreet(curb: curb)
        var dog = Groaner(.zero, collision: street, stats: .init(healthQ12: 210 * 4096, speedQ12: 4096))
        var time = NativeSteps(), random = CombatRandom()
        var hits = [Int]()
        for tick in 1...177 {
            let targetX: Float = route == 2 ? Float(max(0, tick - 51) * 26) / 4096 : 0
            let key = dog.playback.key
            let cylinder = rig.cylinder(dog)
            let mouth = dog.mouth(at: cylinder)
            let result = dog.advance(
                time.next(), towards: [targetX, curb, -1], awake: true, canAttack: true,
                collision: street, random: &random, cylinder: cylinder)
            if result != nil { hits.append(tick) }
            if (221...224).contains(key) {
                #expect(dog.biteSweep.finished == (key >= 222))
            }
            guard let expected = checkpoints[route * 1000 + tick] else { continue }
            let m = dog.movement
            let pos = dog.position * 4096
            let actual = [key, Int(pos.x), Int(-pos.y), Int(-pos.z), m.speed, m.fallSpeed, m.yaw, m.heading]
            #expect(actual == Array(expected.prefix(8)), "route \(route) update \(tick)")
            if expected.count > 8 {
                let origin = mouth * 4096
                #expect([Int(origin.x), Int(-origin.y), Int(-origin.z)] == Array(expected.suffix(3)))
            }
            #expect(m.airborne == (42..<(route == 1 ? 141 : 138)).contains(tick))
            if tick >= 2 { #expect(dog.attacking == (tick < 177)) }
        }
        #expect(hits == [89])
    }
}

// EUR ae9ba34. Combat_HitApply supplies the accumulated damage vector.
// Isolated groaner.c 126–300, 616–744, 884–995, 1042–1135 and
// Chara_MovementUpdate1 with the same timing and math as combatGroanerLeap.
// Unit damage multiplier, 210 HP. Odd routes start in the air after
// update 63. Hit data are already accumulated when the NPC is called.
// Control 5 stays in recoil until the idle link finishes. Stop at
// the first end pose, before any subsequent random control decisions.
@Test func combatGroanerImpulses() throws {
    let street = try combatStreet()
    // Each row is update, position, speed, fall speed, yaw, motion heading,
    // angular speed, flags 1/2/4, controller, animation status and key.
    let traces: [[[Int]]] = [
        [  // Handgun, ground
            [0, 0, 0, 0, 0, 0, 0, 1750, 1024, 2, 5, 4, 191],
            [1, 0, 0, 0, 0, 0, -8, 1750, 1013, 2, 5, 4, 191],
            [2, 0, 0, 0, 0, 0, -16, 1750, 1002, 2, 5, 4, 191],
            [16, 0, 0, 0, 0, 0, -119, 1750, 848, 2, 5, 5, 20],
            [52, 0, 0, 0, 0, 0, -298, 1750, 0, 2, 5, 5, 28],
            [53, 0, 0, 0, 0, 0, -298, 1750, 0, 0, 5, 5, 28],
            [151, 0, 0, 0, 0, 0, -298, -298, 0, 0, 5, 19, 191],
        ],
        [  // Handgun, airborne
            [0, 0, -1966, 910, 0, -8793, 0, 1750, 1024, 6, 3, 21, 217],
            [1, 0, -2038, 910, 0, -8626, 8, 0, 1013, 6, 3, 21, 217],
            [2, 0, -2109, 910, 0, -8459, 8, 0, 1002, 6, 3, 21, 217],
            [16, 0, -2957, 910, 0, -6121, 7, 0, 848, 6, 3, 21, 220],
            [74, 0, -140, 910, 0, 19980, -146, 270, 210, 6, 3, 21, 233],
            [75, 0, 0, 910, 0, 0, -147, 276, 199, 2, 3, 21, 233],
            [76, 0, 0, 910, 0, 0, -148, 282, 188, 2, 3, 21, 233],
            [94, 0, 0, 910, 0, 0, -155, 357, 0, 2, 3, 21, 238],
            [95, 0, 0, 910, 0, 0, -155, 357, 0, 0, 3, 21, 238],
            [114, 0, 0, 910, 0, 0, 357, 357, 0, 0, 4, 33, 363],
        ],
        [  // Three shotgun pellets, ground
            [0, 0, 0, 0, 0, 0, 0, 0, 1024, 2, 7, 14, 191],
            [1, 0, 0, 0, 0, 0, 8, 0, 1013, 2, 7, 14, 191],
            [2, 0, 0, 0, 0, 0, 16, 0, 1002, 2, 7, 14, 191],
            [16, -688, 0, 70, 0, 0, 119, 0, 848, 18, 7, 15, 135],
            [94, -4750, 0, 1896, 0, 0, 358, 0, 0, 18, 7, 15, 155],
            [95, -4799, 0, 1925, 0, 0, 358, 0, 0, 16, 7, 15, 155],
            [248, -5095, 0, 2100, 0, 0, 358, 358, 0, 0, 7, 17, 165],
        ],
        [  // Three shotgun pellets, airborne
            [0, 0, -1966, 910, 0, -8793, 0, 0, 1024, 6, 7, 14, 217],
            [1, 0, -2037, 910, 0, -8458, 8, 0, 1013, 6, 7, 14, 217],
            [2, 0, -2105, 910, 0, -8123, 16, 0, 1002, 6, 7, 14, 217],
            [16, -688, -2766, 980, 0, -3433, 118, 0, 848, 22, 7, 15, 135],
            [71, -3619, -69, 2128, 0, 14992, 343, 0, 243, 22, 7, 15, 149],
            [72, -3671, 0, 2157, 0, 0, 345, 0, 232, 18, 7, 15, 150],
            [73, -3721, 0, 2185, 0, 0, 346, 0, 221, 18, 7, 15, 150],
            [94, -4758, 0, 2794, 0, 0, 356, 0, 0, 18, 7, 15, 155],
            [95, -4809, 0, 2824, 0, 0, 356, 0, 0, 16, 7, 15, 155],
            [248, -5103, 0, 2998, 0, 0, 356, 356, 0, 0, 7, 17, 165],
        ],
        [  // Pipe surprise hit, ground
            [0, 0, 0, 0, 2773, -1970, 0, -1536, 1024, 2, 7, 14, 191],
            [1, -16, -14, -16, 2712, -1635, -8, -1536, 1013, 6, 7, 14, 191],
            [2, -32, -25, -32, 2712, -1300, -16, -1536, 1002, 6, 7, 14, 191],
            [11, -578, -1, -214, 2712, 1715, -84, -1536, 903, 22, 7, 15, 134],
            [12, -651, 0, -238, 2712, 0, -91, -1536, 892, 18, 7, 15, 134],
            [13, -724, 0, -262, 2651, 0, -98, -1536, 881, 18, 7, 15, 135],
            [16, -942, 0, -336, 2467, 0, -119, -1536, 848, 18, 7, 15, 135],
            [94, -5293, 0, -2529, 0, 0, -358, -1536, 0, 18, 7, 15, 155],
            [95, -5342, 0, -2559, 0, 0, -358, -1536, 0, 16, 7, 15, 155],
            [737, -5638, 0, -2740, 0, 0, -358, -358, 0, 0, 9, 38, 110],
        ],
        [  // Pipe surprise hit, airborne
            [0, 0, -1966, 910, 2773, -10763, 0, -1536, 1024, 6, 7, 14, 217],
            [1, -17, -2053, 893, 2773, -10428, -8, -1536, 1013, 6, 7, 14, 217],
            [2, -34, -2137, 876, 2773, -10093, -16, -1536, 1002, 6, 7, 14, 217],
            [16, -960, -3028, 556, 2773, -5403, -118, -1536, 848, 22, 7, 15, 135],
            [80, -5430, -131, -2003, 2773, 16037, -353, -1536, 144, 22, 7, 15, 152],
            [81, -5496, 0, -2050, 2773, 0, -354, -1536, 133, 18, 7, 15, 152],
            [82, -5561, 0, -2096, 2712, 0, -355, -1536, 122, 18, 7, 15, 152],
            [111, -6806, 0, -2978, 939, 0, -356, -1536, 0, 2, 7, 15, 159],
            [112, -6811, 0, -2983, 878, 0, -356, -1536, 0, 0, 7, 15, 160],
            [737, -6841, 0, -2953, 0, 0, -356, -356, 0, 0, 9, 38, 110],
        ],
        [  // Knockdown followed by kick, ground
            [0, 0, 0, 0, 0, 0, 0, 2048, 1024, 2, 6, 6, 191],
            [1, 0, 0, 0, 0, 0, 0, 2048, 0, 2, 6, 6, 191],
            [2, 6, 0, 0, 792, 0, 0, 1024, 0, 0, 6, 6, 191],
            [16, 6, 0, -2147, 0, 0, 0, 0, 0, 16, 6, 7, 41],
            [811, 6, 0, -7597, 0, 0, 0, 0, 0, 0, 9, 36, 15],
        ],
        [  // Knockdown followed by kick, airborne
            [0, 0, -1966, 910, 0, -8793, 0, 2048, 1024, 6, 6, 6, 217],
            [1, 0, -2037, 910, 0, -8458, 0, 2048, 0, 6, 6, 6, 217],
            [2, 7, -2105, 910, 853, -8123, 0, 1024, 0, 4, 6, 6, 217],
            [16, 7, -2766, -1231, 0, -3433, 0, 0, 0, 20, 6, 7, 41],
            [71, 7, -69, -11221, 0, 14992, 0, 0, 0, 20, 6, 7, 55],
            [72, 7, 0, -11407, 0, 0, 0, 0, 0, 16, 6, 7, 56],
            [73, 7, 0, -11407, 0, 0, 0, 0, 0, 0, 6, 7, 56],
            [811, 7, 0, -11407, 0, 0, 0, 0, 0, 0, 9, 36, 15],
        ],
    ]
    for (route, rows) in traces.enumerated() {
        var time = NativeSteps(), random = CombatRandom()
        var dog = Groaner(.zero, collision: street, stats: .init(healthQ12: 210 * 4096, speedQ12: 4096))
        func advance() {
            dog.advance(
                time.next(), towards: [0, 0, -1], awake: true, canAttack: true, collision: street, random: &random)
        }
        if route % 2 == 1 { for _ in 1...63 { advance() } }
        switch route / 2 {
        case 0: dog.hit(damageQ12: 100 * 4096, heading: 1750 * .pi / 2048)
        case 1: dog.hit(damageQ12: 3 * 50 * 4096, heading: 0)
        case 2:
            dog.hit(
                damageQ12: 4 * 70 * 4096, heading: 410 * .pi / 2048,
                impulse: SIMD3<Float>(-2365, 2365, 2365) / 4096)
        default: dog.hit(damageQ12: 110 * 4096, heading: .pi)
        }
        var update = 0
        for expected in rows {
            while update < expected[0] {
                update += 1
                if route >= 6 && update == 2 {
                    dog.hit(damageQ12: 1000 * 4096, heading: .pi, impulse: [0.25, 0, 0])
                }
                advance()
            }
            let m = dog.movement
            let pos = dog.position * 4096
            let status = dog.playback.motion.rawValue * 2 + (dog.playback.linking ? 0 : 1)
            let flags = (m.reacting ? 2 : 0) | (m.airborne ? 4 : 0) | (m.sliding ? 16 : 0)
            let actual = [
                update, Int(pos.x), Int(-pos.y), Int(-pos.z), m.speed, m.fallSpeed, m.yaw, m.heading,
                m.turnRate, flags, dog.control?.rawValue ?? 0, status, dog.playback.key,
            ]
            #expect(actual == expected, "route \(route) update \(update)")
        }
        #expect(dog.hp == [110, 60, 0, 0][route / 2])
    }
}

// Groaner_ControlJumpAttack 713–721 and Combat_MeleeHitCheck 1638–1844.
// At yaw 0, the strike extends from 409 to 1638 with half-height and
// half-width 614. Harry's top is -6553 and his hit radius is 942.
@Test func combatBiteWindow() throws {
    let street = try combatStreet()
    func strike(
        _ sweep: inout MeleeSweep, _ key: Int, x: Int = 0, y: Int = 3276,
        z: Int = 1024, wall: TownCollision? = nil
    ) -> MeleeSweep.Impact? {
        let mouth = SIMD3<Float>(Float(x), Float(y), 0) / 4096
        return sweep.bite(
            key: key, mouth: mouth, yaw: 0, eye: [0, 0.5, 0],
            player: [0, 0, -Float(z) / 4096], collision: wall ?? street)
    }
    for key in 221...224 {
        var bite = MeleeSweep()
        #expect((strike(&bite, key) != nil) == (222...223).contains(key))
        #expect(strike(&bite, key) == nil)
    }
    for d in -1...1 {
        var side = MeleeSweep(), top = MeleeSweep(), reach = MeleeSweep()
        #expect((strike(&side, 222, x: 1556 + d) != nil) == (d <= 0))
        #expect((strike(&top, 222, y: 7167 + d) != nil) == (d <= 0))
        #expect((strike(&reach, 222, z: 2580 + d) != nil) == (d <= 0))
    }
    // A previous miss must still seed the subsequent sweep, even
    // when neither endpoint overlaps Harry. The first step grazes him.
    var moving = MeleeSweep()
    #expect(strike(&moving, 222, x: -3000) == nil)
    #expect(strike(&moving, 223, x: 3000)?.sample == 1)
    #expect(strike(&moving, 223) == nil)
    let fence = StreetBarrier(start: [-1, -0.15], end: [1, -0.15], radius: 0, height: 2)
    var blocked = MeleeSweep()
    let wall = try combatStreet(walls: [fence])
    #expect(strike(&blocked, 222, z: 2400, wall: wall) == nil)
    #expect(strike(&blocked, 223, z: 2400) != nil)

    let trace = CombatTrace(bodies: [.harry([0.25, 0, 0])], collision: street)
    for attack in [MeleeSweep.Attack.kick, .stomp] {
        let foot = MeleeLine(hand: [0, 0.125, 0], direction: [1, 0, 0])
        var swing = MeleeSweep()
        let contact = swing.finish(attack, offset: attack.window.lowerBound, player: .zero, line: foot, trace: trace)
        let hit = try #require(contact)
        #expect(hit.impulse == (attack == .kick ? SIMD3<Float>(0.25, 0, 0) : .zero))
    }
}

// Fix a live target five metres behind Harry. The first shot has
// no lock or hit. Turn, raise the shotgun, acquire the same slot and
// fire. This checks the practice adapter without depending on which
// flank the other dog happens to choose on the PAL street.
@Test func combatQuickTurnReacquires() {
    var f = RangeFixture(distance: 5)
    let spawn = f.player.groundPosition
    f.player.place(at: spawn, facing: 0, collision: f.collision)
    f.tap(.attack)
    f.advance(96)
    #expect(f.scene.target == nil && f.scene.status.rounds == 14)
    #expect(f.scene.dogs[0].hp == 210)
    // Player_CharaTurn_0 rejects the chord during the recoil.
    #expect(f.scene.phase == .firing)
    f.advance(1, controls: [.stepLeft, .stepRight])
    #expect(f.player.action != .aboutFace)
    for _ in 0..<150 where f.scene.phase != .lowered { f.advance(1) }
    #expect(f.scene.phase == .lowered)
    // The final reverse key 570 hands off to the idle link. At t=199
    // the C accumulator is still 4095. Input opens after 503 on t=200.
    f.advance(24)
    #expect(f.player.locomotion?.status == 52 && f.player.locomotion?.alpha == 4095)
    f.advance(1)
    #expect(f.player.locomotion?.status == 53)
    f.advance(1, controls: [.stepLeft, .stepRight])
    #expect(f.player.action == .aboutFace)
    f.advance(59)
    #expect(abs(abs(f.player.yaw) - .pi) < 0.0001)
    f.tap(.select(.shotgun))
    f.scene.key(.aim, down: true)
    f.advance(120)
    #expect(f.scene.target == 0)
    f.scene.key(.attack, down: true)
    f.advance(360)
    #expect(f.scene.hp == 100 && f.scene.dogs[0].hp == 0)
}
