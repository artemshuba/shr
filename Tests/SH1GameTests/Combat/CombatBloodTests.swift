import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private let particleCamera = CameraPose(position: .zero, yaw: 0, pitch: 0)
private func pavement(_ point: SIMD2<Int>) -> BloodSurface { BloodSurface(height: 0, material: 1) }

@Test func combatFloorBlood() {
    // func_800611C0 (ae9ba34), Q12 age 408 per tile, radius capped at size << 5.
    func mark(_ age: Int) -> CombatEffects.Stain {
        CombatEffects.Stain(slot: 0, position: .zero, pattern: 8, size: 12, time: age)
    }
    #expect(mark(407).column == 0 && mark(407).row == 0)
    #expect(mark(408).row == 1 && mark(408).radius == 96.0 / 4096)
    #expect(mark(409).row == 1)
    #expect(mark(1632).radius == 384.0 / 4096)
    #expect(mark(3264).row == 7 && mark(3264).radius == 384.0 / 4096)

    let impact = SIMD3<Float>(0, 1, 0)
    var flat = CombatEffects(), random = CombatRandom()
    flat.hit(
        at: impact, size: 2, owner: 0, anchor: impact, camera: particleCamera,
        surface: pavement, random: &random)
    var edge = flat, edgeRandom = random
    #expect(flat.stains.isEmpty)
    var taps = 0
    for _ in 0..<50 {
        let step = CombatStep(vCount: 625)
        flat.advance(step, camera: particleCamera, surface: pavement, random: &random) { _ in impact }
        edge.advance(
            step, camera: particleCamera,
            surface: { _ in
                taps += 1
                return BloodSurface(height: taps == 4 ? 820 : 0, material: 1)
            }, random: &edgeRandom
        ) { _ in impact }
    }
    #expect(taps == 4 && edge.stains.isEmpty)
    #expect(flat.sprites.isEmpty && flat.stains.count == 1)
    #expect(flat.stains.first?.point.y == 0 && flat.stains.first?.row == 7)
}

@Test func combatEffectsLifetime() {
    var f = RangeFixture(distance: 2)
    f.tap(.attack)
    f.advance(50)
    #expect(f.scene.effects.flash == nil)
    f.advance(1)
    #expect(f.scene.effects.flash != nil)
    #expect(f.scene.effects.sprites.filter { $0.smoke }.count == 3)
    #expect(f.scene.effects.sprites.filter { !$0.smoke }.count == 3)
    f.advance(5)
    #expect(f.scene.effects.flash != nil)
    f.advance(1)
    #expect(f.scene.effects.flash == nil)
    f.advance(155)
    #expect(f.scene.effects.sprites.isEmpty)
    var miss = RangeFixture(distance: 6, blocked: true)
    miss.tap(.select(.shotgun))
    miss.tap(.attack)
    miss.advance(100)
    #expect(miss.scene.effects.flash?.weapon == .shotgun)
    #expect(miss.scene.effects.sprites.count == 5)
    #expect(miss.scene.effects.sprites.allSatisfy { $0.smoke })
}

// ae9ba34 EUR player_control.c 3031–3092, 8038–8047, combat.c 592–620,
// 1218–1238, 1523, 1739–1746 and ray.c 629/683. Geometry leaves the
// character null and the pipe rejects an obstructed target before HitApply.
// Only the attack sound and (for firearms) the muzzle particles survive.
// A centred free ray goes +Z in the host convention. Native 120 Hz.
@Test func combatStreetImpacts() {
    enum Surface: CaseIterable { case wall, post, miss }
    for (weapon, tick, sound, smoke) in [
        (Weapon.handgun, 96, 1283, 3), (.shotgun, 100, 1287, 5), (.rifle, 51, 1290, 3), (.pipe, 79, 1294, 0),
    ] {
        for surface in Surface.allCases {
            let near = weapon == .pipe && surface != .miss
            let distance: Float = near ? 1 : 25
            let z = -146 - distance + (near ? 0.5 : 1)
            let barriers: [StreetBarrier] =
                switch surface {
                case .wall: [StreetBarrier(start: [-10, z], end: [-3, z], radius: 0.02, height: 2)]
                case .post: [StreetBarrier(start: [-5.5, z], end: [-5.5, z], radius: near ? 0.09 : 0.32, height: 2)]
                case .miss: []
                }
            var f = RangeFixture(distance: distance, barriers: barriers)
            let trace = CombatTrace(bodies: [], collision: f.collision)
            let contact = trace.contact(
                from: f.player.position + [0, 0.8, 0], along: [0, 0, weapon == .rifle ? 15 : 12])
            #expect(contact?.object == (surface == .miss ? nil : .street(chunk: 0, shape: 0)))
            f.tap(.select(weapon))
            f.tap(.attack)
            for i in 1...(tick + 1) {
                f.advance(1)
                let events = f.scene.sounds.compactMap { event -> Int? in
                    if case .cue = event.sample { return nil }
                    return event.sample.id
                }
                #expect(events == (i == tick ? [sound] : []), "\(surface) \(weapon) tick \(i)")
                #expect(f.scene.dogs[0].hp == 210)
                #expect(f.scene.effects.stains.isEmpty)
                #expect(f.scene.effects.sprites.allSatisfy { $0.smoke })
                if i == tick {
                    #expect(f.scene.effects.sprites.count == smoke)
                    #expect((f.scene.effects.flash != nil) == (weapon != .pipe))
                }
            }
        }
    }
}

// ae9ba34 EUR env_effects.c Particle_FreeSlotGet, func_8005F6B0,
// func_8005E89C, func_80060044 through the lifetime test, and func_800611C0.
// Isolated C, main/rng.c seed 1514, vCount 625 (162/1589), stationary NPC,
// default colour, flat IPD material 1. Projection and clipping bypassed.
// No snow or other callers consume the stream. Coordinates are PS1 Q12.
struct BloodFixture {
    var effects = CombatEffects()
    var random = CombatRandom()
    var camera = particleCamera
    static let step = CombatStep(vCount: 625)

    mutating func hit(_ x: Int = 0, _ z: Int = 0, surface: (SIMD2<Int>) -> BloodSurface = pavement) {
        effects.hit(
            at: [Float(x), 1, -Float(z)], size: 2, owner: 0, anchor: .zero, camera: camera,
            surface: surface, random: &random)
    }

    mutating func step(
        _ ticks: Int = 1, rain: Bool = false,
        surface: (SIMD2<Int>) -> BloodSurface = pavement
    ) {
        for _ in 0..<ticks {
            effects.advance(Self.step, camera: camera, rain: rain, surface: surface, random: &random) { _ in .zero }
        }
    }
}

// ae9ba34 EUR combat.c 1433–1523 and env_effects.c 678–762,
// 934,1073,1362,1769. Each particle retains the CLUT of its own hit.
@Test func combatBloodPalette() throws {
    let sources: [BloodSource] = [.harry, .air, .groaner, .scratcher]
    #expect(sources.map(\.rawValue) == [1, 2, 6, 8])
    var f = BloodFixture()
    for (i, source) in sources.enumerated() {
        f.effects.hit(
            at: [Float(i), 1, 0], size: 2, owner: i - 1, blood: source, anchor: .zero,
            camera: f.camera, surface: pavement, random: &f.random)
    }
    f.step()
    #expect(f.effects.sprites.map { $0.tile.palette } == [0, 0, 0, 0, 0, 0, 6, 6])
    #expect(f.effects.sprites.last?.tile.pageOrigin == SIMD2(512, 256))
    f.step(20)
    #expect(f.effects.stains.map { $0.tile.palette } == [0, 0, 0, 6])
    #expect(f.effects.stains.last?.tile.pageOrigin == SIMD2(512, 256))
}

@Test func combatBloodSurfaceEdges() throws {
    for material in [0, 1, 6, 7, 8, 11, 12] {
        let rejected = [0, 7, 12].contains(material)
        var f = BloodFixture()
        f.hit { _ in BloodSurface(height: 0, material: material) }
        #expect(f.effects.activeCount == (rejected ? 2 : 3))
        #expect(f.effects.splats[0] == (rejected ? -1 : 2))
        f.step(38)
        #expect(f.effects.stains.count == (rejected ? 0 : 1))
    }
    for difference in [818, 819, 820] {
        var f = BloodFixture()
        f.hit { _ in BloodSurface(height: -4096 - difference, material: 1) }
        #expect(f.effects.splats[0] == (difference <= 819 ? 2 : -1))
        for probe in 0..<4 {
            var edge = BloodFixture(), taps = [SIMD2<Int>]()
            edge.hit()
            edge.step(11)
            #expect(edge.effects.stains.isEmpty && edge.effects.splats[0] == 2)
            edge.step { point in
                taps.append(point)
                return BloodSurface(height: taps.count == probe + 1 ? difference : 0, material: 1)
            }
            #expect(taps == [[-416, -345], [-1248, -345], [-832, 71], [-832, -761]])
            #expect(edge.effects.stains.isEmpty && edge.effects.splats[0] == (difference <= 819 ? 2 : -1))
            edge.step()
            #expect(edge.effects.stains.count == (difference <= 819 ? 1 : 0))
        }
    }
    var filled = BloodFixture()
    for _ in 0..<66 { filled.hit() }
    #expect(filled.effects.activeCount == 198)
    filled.effects.shoot(at: .zero, yaw: 0, pitch: 1024, weapon: .shotgun, random: &filled.random)
    filled.hit()
    filled.step()
    #expect(filled.effects.activeCount == 200)
    #expect(filled.effects.flash?.weapon == .shotgun)
    #expect(filled.effects.sprites.filter(\.smoke).count == 1)
    #expect(filled.effects.sprites.count == 133)
}

@Test func combatStainWeather() throws {
    var f = BloodFixture()
    f.hit()
    f.step(12)
    #expect(f.effects.stains.isEmpty)
    var tick = 12
    func sample(_ target: Int, _ age: Int, _ intensity: Int, _ radius: Int, wet: Bool = false) throws {
        f.step(target - tick, rain: wet)
        tick = target
        let mark = try #require(f.effects.stains.first)
        #expect(mark.slot == 2 && mark.position == [-832, 0, -345] && mark.pattern == 2 && mark.size == 13)
        #expect(mark.time == age && mark.intensity == intensity && mark.radius * 4096 == Float(radius))
        #expect(mark.phase == (target < 32 ? .growing : .settled))
    }
    try sample(13, 241, 249, 20)
    try sample(14, 403, 237, 61)
    try sample(16, 727, 211, 144)
    try sample(20, 1375, 160, 309)
    try sample(31, 3157, 128, 416)
    try sample(32, 3264, 128, 416)
    var dry = f
    try sample(33, 3426, 128, 416, wet: true)
    try sample(41, 4722, 128, 416, wet: true)
    try sample(42, 4884, 127, 416, wet: true)
    try sample(43, 5046, 127, 416, wet: true)
    try sample(980, 156840, 33, 416, wet: true)
    try sample(981, 157002, 32, 416, wet: true)
    try sample(982, 157164, 32, 416, wet: true)
    try sample(1277, 204800, 32, 416, wet: true)
    try sample(1281, 204800, 32, 416)
    dry.step(1249)
    #expect(dry.effects.stains.first?.time == 3264 && dry.effects.stains.first?.intensity == 128)
}

@Test func combatStainReplacement() throws {
    var f = BloodFixture()
    f.hit()
    f.step(38)
    for i in 1..<150 {
        f.hit(i % 17 - 8, i % 11 - 5)
        f.step(38)
    }
    #expect(f.effects.stains.count == 150 && f.effects.splats[0] == 88)
    #expect(f.effects.splats.allSatisfy { $0 >= 0 })
    var reversed = f
    reversed.camera.yaw = .pi
    reversed.hit()
    reversed.step()
    let alternate = try #require(reversed.effects.stains.first { $0.phase == .retiring })
    #expect(alternate.slot == 85 && alternate.position == [-32670, 0, 13308])

    f.hit()
    #expect(f.effects.splats[0] == 100 && !f.effects.splats.contains(157))
    #expect(f.effects.activeCount == 153)
    for t in 1...22 {
        f.step()
        let old = f.effects.stains.first { $0.slot == 157 }
        if t < 21 {
            let mark = try #require(old)
            #expect(mark.phase == .retiring && mark.row == 7 && mark.radius * 4096 == 544)
            #expect(mark.position == [33146, 0, -11487] && mark.time == t * 162)
            #expect(mark.intensity == 128 - (t - 1) * 162 * 8 / 204)
        } else {
            #expect(old == nil && f.effects.stains.count == 150)
        }
    }
}

// MAP0_S00.header, game_boot/load_screen.c and Particle_EnvironmentSet.
// The PAL header has a four-byte displacement after the first pointers.
@Test(.needsDisc)
func combatParticleBuffer() throws {
    let map = try TestDisc.library().file("VIN/MAP0_S00.BIN")
    try map.check(0, 0x60)
    #expect(map.u16(0x1a) == 0x0201)  // environment 2, snow enabled, rain disabled
    #expect(map.u16(0x54) == 200 && map.u16(0x5c) == 150)
    #expect(map.u32(0x58) - map.u32(0x50) == map.u16(0x54) * 20)
}

@Test func combatStainDistanceLimits() throws {
    var f = BloodFixture()
    f.hit()
    f.step(38)
    let mark = try #require(f.effects.stains.first)
    for offset in [-1, 0, 1] {
        var seen = f
        seen.camera.position = mark.point + [Float(20 * 4096 + offset) / 4096, 0, 0]
        seen.step()
        #expect(seen.effects.stains.isEmpty == (offset > 0))
        #expect(seen.effects.splats[0] == mark.slot)
        // The retirement test uses the focus 2 m ahead, not the eye.
        var far = f
        far.camera.position = mark.point + [Float(80 * 4096 + offset) / 4096, 0, 2]
        far.hit()
        #expect(far.effects.splats.contains(mark.slot) == (offset <= 0))
    }
}

// ae9ba34 EUR env_effects.c 1174–1285 and 1610–1720, native POLY_FT4
// order. Number the tile's corners as x + 2*y. The tables differ by
// swapping U and V, even for the same low three orientation bits.
@Test func combatTileCorners() {
    func order(_ tile: CombatTile) -> Int {
        (0..<4).reduce(0) { result, index in
            let sample = tile.texel(index)
            return result * 10 + (sample.x & 31) / 31 + 2 * ((sample.y & 31) / 31)
        }
    }
    for (kind, expected) in [
        (CombatTile.Kind.blood, [213, 2031, 2301, 123, 3120, 1302, 1032, 3210]),
        (.stain, [123, 1032, 1302, 213, 3210, 2301, 2031, 3120]),
    ] {
        for (i, value) in expected.enumerated() {
            #expect(order(CombatTile(kind: kind, column: 2, row: 3, orientation: i, intensity: 80)) == value)
        }
    }
    #expect(order(CombatTile(kind: .flash, column: 7, row: 4, orientation: 1, intensity: 48)) == 1032)
}

// ae9ba34 EUR func_8006342C, func_80063A50, func_80064334,
// func_8005F6B0 and func_80060044. Isolated with a zero muzzle,
// stationary target, default blood, no wind, clipping or other draws.
// Seed 1514 per run. Each row is the packet at vCount 625, delta 162.
@Test func combatParticlePackets() throws {
    for shotgun in [false, true] {
        var f = BloodFixture()
        f.effects.shoot(at: .zero, yaw: 0, pitch: 1024, weapon: shotgun ? .shotgun : .handgun, random: &f.random)
        let rows =
            shotgun
            ? [
                [98, 0, 48], [98, 133, 89], [98, 320, 97], [112, 469, 86], [130, 653, 73], [147, 828, 60],
                [160, 965, 50], [172, 1095, 40], [190, 1282, 27], [205, 1434, 15], [221, 1597, 4],
            ]
            : [
                [98, 0, 48], [98, 185, 105], [98, 346, 95], [114, 515, 83], [128, 664, 72], [142, 812, 61],
                [160, 999, 47], [176, 1162, 35], [191, 1314, 24], [207, 1476, 12],
            ]
        #expect(f.effects.flash == nil && f.effects.sprites.isEmpty)
        for t in 1...12 {
            f.step()
            if t <= 2 {
                let flash = try #require(f.effects.flash)
                #expect(flash.elapsed == t * 162 && flash.roll == 338 && !flash.mirrored)
                #expect(flash.tile.texel(0) == [224, 128] && flash.tile.texel(3) == [255, 159])
                // libkmath.s 404–510, GPL/GPF with 12-bit shifts. Raw
                // registers at roll 338 for strips 0, 2 and 5, in Q8.
                let corners: [[SIMD3<Int>]] =
                    shotgun
                    ? [
                        [[-2, -26, 34], [21, -15, 33], [-12, -6, 0], [11, 5, -1]],
                        [[21, 14, 33], [-2, 25, 34], [11, -6, -1], [-12, 5, 0]],
                        [[-22, -15, 33], [0, -26, 34], [-12, 5, -1], [11, -6, 0]],
                    ]
                    : [
                        [[0, -22, 47], [18, -13, 47], [-10, -5, 0], [9, 4, -1]],
                        [[18, 12, 47], [0, 21, 47], [8, -5, -1], [-9, 4, 0]],
                        [[-19, -13, 47], [-1, -22, 47], [-9, 4, -1], [8, -5, 0]],
                    ]
                for (i, expected) in zip([0, 2, 5], corners) {
                    let vertices = flash.strip(i).map { ParticlePoint(particle: $0) &>> 4 }
                    #expect(vertices == expected)
                }
            } else {
                #expect(f.effects.flash == nil)
            }
            if t == 1 {
                #expect(f.effects.sprites.map(\.row) == (shotgun ? [5, 6, 7, 5, 6] : [5, 6, 7]))
                #expect(
                    f.effects.sprites.map { $0.tile.texel(0).y }
                        == (shotgun ? [160, 192, 224, 160, 192] : [160, 192, 224]))
            }
            if t <= rows.count {
                let first = try #require(f.effects.sprites.first)
                let row = rows[t - 1]
                #expect(first.position == [row[0], 118, 125])
                #expect(first.sample == row[1] && first.intensity == row[2])
                #expect(first.tile.texel(3) == [255, 191])
            } else if t == 11 {
                #expect(f.effects.sprites.map(\.intensity) == [7, 2])
            } else {
                #expect(f.effects.sprites.isEmpty)
            }
        }
        #expect(f.effects.activeCount == 0)
    }

    var f = BloodFixture()
    f.hit()
    for t in 1...33 {
        f.step()
        if t <= 31 {
            let first = try #require(f.effects.sprites.first)
            let age = 134 + (t - 1) * 162
            #expect(first.pattern == 12 && first.sample == age && first.position == [83, -4013, 227])
            #expect(first.intensity == max(0, 255 - age * 16 / 327))
            #expect(first.tile.texel(0) == [192, min(7, age / 327) * 32 + 31])
            #expect(first.tile.texel(3) == [223, min(7, age / 327) * 32])
        } else {
            #expect(f.effects.sprites.isEmpty)
        }
    }
}

// ae9ba34 EUR env_effects.c 42–95,346–380,678–780,1803–1859,
// 1884–1995,2065–2080 compiled in isolation. Seed 1514, NPC #2,
// (-153,0,855), floor 0, dry, Q12 dt=164. Each run starts empty.
@Test func combatBloodPools() throws {
    let rows = [
        [[0, -123, 1353, 131, 2, 0], [1, -671, 768, 116, 3, 0]],
        [[0, 661, 837, 131, 2, 0], [1, -1010, 641, 116, 3, 0]],
        [[0, 6, 744, 131, 2, 0], [1, 426, 650, 116, 3, 0]],
        [[0, -470, 669, 58, 2, 6], [1, 746, 1194, 60, 3, 6], [2, 400, 1283, 66, 3, 6]],
        [[0, -37, -266, 90, 2, 0], [1, 487, -968, 94, 3, 0], [2, 158, -2950, 82, 3, 0]],
        [[0, 424, 1230, 60, 2, 6]], [[0, -617, 483, 60, 2, 6]],
        [[0, -267, 359, 106, 2, 0], [1, 664, 1114, 95, 3, 0]],
        [[0, 3542, 4165, 105, 2, 0], [1, 4472, 4067, 119, 3, 0]],
        [[0, 4469, 853, 105, 2, 0], [1, 2846, -47, 119, 3, 0]],
        [[0, 17, 1095, 84, 2, 0], [1, -219, 457, 78, 3, 0], [2, 352, 1798, 72, 3, 0]],
        [[0, 325, 1221, 84, 2, 0], [1, -1154, 1121, 78, 3, 0], [2, -1882, 992, 72, 3, 0]],
        [[0, 2011, 1936, 84, 2, 0], [1, 650, 1271, 78, 3, 0], [2, 611, 1396, 72, 3, 0]],
    ]
    let step = CombatStep(vCount: 632)
    try #require(step.delta == 164)
    for (index, layout) in BloodLayout.allCases.enumerated() {
        var fx = CombatEffects()
        var stream = CombatRandom()
        let yaw = [0, -1024, 512, 705, 2037, 512, 512, 512, 705, -1024, 512, -1024, 705][index]
        fx.spill(layout, owner: 2, at: [-153, 0, 855], yaw: yaw, surface: pavement, random: &stream)
        let seeds: [UInt32] = [1778080517, 2400099796, 2977880839]
        #expect(stream.seed == seeds[rows[index].count - 1])
        #expect(fx.activeCount == rows[index].count && fx.splats.allSatisfy { $0 == -1 })
        for tick in 1...212 {
            var probes: [SIMD2<Int>] = []
            fx.advance(
                step, camera: particleCamera, ownerCount: 3,
                surface: { p in
                    probes.append(p)
                    return pavement(p)
                }, random: &stream
            ) { _ in .zero }
            guard layout == .scratcher else { continue }
            if tick == 50 {
                #expect(fx.pools.map(\.slot) == [0, 2])
                #expect(fx.pools.map(\.sample) == [3116, 4100])
                #expect(fx.pools.map(\.radius) == [8, 13])
                #expect(stream.seed == 3102456317)
            }
            if tick == 75 {
                #expect(fx.pools.map(\.sample) == [7216, 3772, 8200])
                #expect(fx.pools.map(\.radius) == [20, 11, 26])
                #expect(probes.count == 12)
                #expect(
                    probes.enumerated().filter { $0.offset % 4 == 0 }.map(\.element)
                        == [[-630, 509], [666, 1194], [192, 1075]])
                #expect(stream.seed == 2624125951)
                let odd = try #require(fx.pools.first { $0.slot == 1 })
                #expect(odd.vertex(0, 0) * 256 == [35, 0, -63])
                #expect(odd.vertex(4, 4) * 256 == [55, 0, -83])
                #expect(odd.tile(0, 0).texel(0) == [224, 96])
                #expect(odd.tile(3, 3).texel(3) == [255, 127])
            }
        }
        let state = fx.pools.map {
            [$0.slot, $0.position.x, $0.position.z, $0.radius, $0.pattern, $0.tile(0, 0).palette]
        }
        #expect(state == rows[index])
        #expect(fx.pools.allSatisfy { $0.owner == 2 && $0.time == 20500 && $0.intensity == 160 })
        if layout == .scratcher { #expect(stream.seed == 2243348512) }
        fx.advance(step, camera: particleCamera, ownerCount: 2, surface: pavement, random: &stream) { _ in .zero }
        #expect(fx.activeCount == 0 && fx.pools.isEmpty)
    }
}

@Test func combatBloodPoolEdges() throws {
    var f = BloodFixture()
    var probes = 0
    f.effects.spill(
        .scratcher, owner: 0, at: [-153, 0, 855], yaw: 705,
        surface: { _ in
            defer { probes += 1 }
            return BloodSurface(height: probes == 1 ? 615 : -614, material: 7)
        }, random: &f.random)
    #expect(f.random.seed == 2332985894 && f.effects.activeCount == 2)
    f.step(220)
    #expect(f.effects.pools.map(\.slot) == [0, 2])
    let third = try #require(f.effects.pools.last)
    #expect(third.position == [2027, 0, 2263] && third.limit == 71 && third.pattern == 1)

    // Strict delay, inclusive 20 m Manhattan range. A growth probe
    // sees all four corners even when the first one stops the spread.
    for (height, material) in [(0, 0), (0, 7), (0, 12), (615, 1), (-615, 1), (614, 1)] {
        var p = CombatEffects.Pool(
            slot: 0, owner: 0, layout: .air, position: .zero,
            pattern: 1, limit: 82, time: 8191)
        var r = CombatRandom(recording: true)
        probes = 0
        func tick(_ dt: Int, _ far: Int = 0, rain: Bool = false) -> Bool {
            p.advance(
                delta: dt, eye: [40960, 40960 + far], rain: rain,
                surface: { _ in
                    probes += 1
                    return BloodSurface(height: height, material: material)
                }, random: &r)
        }
        #expect(!tick(2049) && p.waiting)
        #expect(!tick(1) && !p.waiting && p.time == 0)
        #expect(!tick(10240, 1) && probes == 0 && r.draws?.isEmpty == true)
        #expect(tick(164) && probes == 4 && p.radius == 41 && r.draws?.count == 1)
        let open = height == 614
        #expect(p.limit == (open ? 82 : 41) && p.time == (open ? 10404 : 20480))
        #expect(tick(164) && probes == (open ? 8 : 4))
        #expect(!tick(45 * 4096, 1, rain: true))
        #expect(tick(164, rain: true) && p.time == 45 * 4096 && p.intensity == 32)
    }

    var full = CombatEffects()
    var r = CombatRandom(recording: true)
    for _ in 0..<68 { full.spill(.air, owner: 0, at: .zero, yaw: 0, surface: pavement, random: &r) }
    #expect(full.activeCount == 200 && r.draws?.count == 1000)
    #expect(full.splats.allSatisfy { $0 < 0 })
}

/// func_800625F4 and func_80062708 with particle type 4: nobody owns such a pool, it does not wait, and func_8005E70C
/// leaves it alone.
@Test func poolsOfTheMapStay() throws {
    var f = BloodFixture()
    f.random = CombatRandom(recording: true)
    f.effects.bloodColor = .green
    f.effects.pour(at: .zero, size: 72, kind: 2, isGrown: true, random: &f.random)
    f.effects.pour(at: [0, 0, 1], size: 110, kind: 15, isGrown: false, random: &f.random)
    #expect(f.random.draws?.count == 2)

    f.step()
    let grown = try #require(f.effects.pools.first)
    #expect(grown.isOfMap && grown.radius == 72 && grown.palette == 6 && grown.intensity == 160)
    // The second one begins with nothing.
    #expect(f.effects.pools.count == 1)

    f.step(100)
    let radii = f.effects.pools.map(\.radius)
    #expect(radii.count == 2 && radii[0] == 72 && (2..<110).contains(radii[1]))

    f.effects.clearBlood()
    f.step(700)
    // The option for the color leaves the blood of kind 15 red.
    #expect(f.effects.pools.map(\.radius) == [72, 110] && f.effects.pools.map(\.palette) == [6, 0])
}

// Groaner_ControlDeath, groaner.c 998–1040. Only an incoming
// death-end row with zero motion may set flag 6, even if targeted.
@Test func combatGroanerBlood() {
    let arena = RangeFixture(distance: 4).collision
    for (heading, layout) in [
        (Float.pi, BloodLayout.groanerFront), (-Float.pi / 2, .groanerRight),
        (Float.pi / 2, .groanerLeft),
    ] {
        var dog = Groaner(.zero, collision: arena, stats: GroanerStats(healthQ12: 4096, speedQ12: 4096))
        var stream = CombatRandom(), clock = NativeSteps(), found: [BloodLayout] = []
        dog.hit(damageQ12: 4096, heading: heading)
        for t in 0..<1200 {
            let atRest = dog.phase == .down && !dog.movement.airborne && dog.movement.speed == 0
            let position = ParticlePoint(particle: dog.position)
            let yaw = dog.movement.yaw
            dog.advance(
                clock.next(), towards: [0, 0, -2], awake: true, canAttack: true,
                collision: arena, random: &stream, targeted: t < 1150
            ) { type, p, a, _ in
                #expect(atRest && p == position && yaw == a)
                found.append(type)
            }
        }
        #expect(found == [layout])
        #expect(dog.healthQ12 == -1)
    }
}

/// Combat_HitApply sets the size to 1 for Chara_Bloodsucker before func_8005F6B0 draws from it. The tiles are those of
/// the Creeper.
@Test func combatBloodsuckerBlood() throws {
    #expect((1...6).allSatisfy { BloodSource.bloodsucker.size(ofHit: $0) == 1 })
    #expect((1...6).allSatisfy { BloodSource.creeper.size(ofHit: $0) == $0 })

    let street = try combatStreet()
    /// The state of the generator after the hit. Every drop draws from it.
    func seed(_ blood: BloodSource, size: Int) -> UInt32 {
        var field = CombatField(random: CombatRandom(seed: 1514))
        field.bleed(at: [0, 1, 0], size: size, owner: 0, blood: blood, anchor: .zero, on: street)
        return field.random.seed
    }
    #expect(seed(.bloodsucker, size: 5) == seed(.creeper, size: 1))
    #expect(seed(.creeper, size: 5) != seed(.creeper, size: 1))
    #expect(BloodSource.bloodsucker.palette(in: .normal) == 6 && BloodSource.bloodsucker.rawValue == 12)
}

/// func_8005F55C with each `extraBloodColor`.
@Test func optionsColorOnlyRedBlood() {
    func palettes(_ blood: BloodSource) -> [Int] { GameOptions.BloodColor.allCases.map(blood.palette(in:)) }
    for blood in [BloodSource.harry, .groaner, .splitHead, .monsterCybil] { #expect(palettes(blood) == [0, 6, 7, 4]) }
    #expect(palettes(.creeper) == [6, 6, 6, 6] && palettes(.twinfeeler) == [7, 7, 7, 7])
    #expect(palettes(.stalker) == [9, 9, 9, 9])
}
