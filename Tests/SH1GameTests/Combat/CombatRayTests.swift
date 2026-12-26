import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR rng.c + player_control.c Rng_RandQ12, seed 1514.
// Start with the top 15 bits of each LCG state, XOR with twice that value.
@Test func combatSpreadAndContact() {
    var random = CombatRandom()
    #expect((0..<4).map { _ in random.randomQ12() } == [1918, 2814, 2436, 3555])
    #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 8192])) == 0)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 2048, target: ShotTarget(deltaQ12: [0, 0, 16384])) == 60)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 2048, target: ShotTarget(deltaQ12: [0, 0, 16425])) == 60)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 5120, target: nil) == 68)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 8192, target: ShotTarget(deltaQ12: [0, 0, 20480])) == 17)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 12288, target: ShotTarget(deltaQ12: [0, 0, 20480])) == 17)

    // First random pair scales the initial 119 to 55 then 37 angle
    // units. At six metres the vertical miss exceeds 0.30 m. Holding
    // for two seconds reduces the same offset to four units.
    // Isolate only those draws with a fixed Q8 ray and body.
    let six = BodyVolume(center: [0, 0.6, 6], bottom: 0.3, top: 0.8, radius: 0.25)
    let line = CombatTrace(bodies: [six], collision: RangeFixture(distance: 6).collision)
    let gun = GunRay(origin: [0, 205.0 / 256, 0], yaw: 2048, pitch: 1002)
    for aimTime in [0, 8192] {
        var stream = CombatRandom()
        let hits = stream.fire(
            weapon: .handgun, ray: gun, aimTime: aimTime, target: ShotTarget(deltaQ12: [0, 0, 24576]), trace: line)
        #expect(hits.map { $0.damage } == (aimTime == 0 ? [] : [371900]))
    }
    var careful = RangeFixture(distance: 6)
    careful.scene.key(.aim, down: true)
    careful.advance(309)
    careful.tap(.attack)
    careful.advance(11)
    #expect(careful.scene.dogs[0].hp < 210)

    let body = BodyVolume(center: [0, 0.5, -4], bottom: 0.3, top: 0.8, radius: 0.25)
    #expect(body.contact(from: [0, 1, 0], along: [0, 0, -12]) == nil)
    #expect(body.contact(from: [0, 0.5, 0], along: [0, 0, -12]) == 0.3125)
    let collision = RangeFixture(distance: 5).collision
    let farther = BodyVolume(center: [0, 0.5, -7], bottom: 0.3, top: 0.8, radius: 0.25)
    let trace = CombatTrace(bodies: [farther, body], collision: collision)
    #expect(trace.first(from: [0, 0.5, 0], along: [0, 0, -12])?.index == 1)
    #expect(trace.lock(from: [0, 0.5, 0], yaw: 0, previous: nil, search: AimRules().raise)?.index == 1)
    #expect(trace.lock(from: [0, 0.5, 0], yaw: .pi / 3, previous: 1, search: AimRules().raise)?.index == nil)
    // weapon_data.c, 12 m reach. Collision_HitAlphaGet rejects
    // tangency when the last point is exactly one radius away.
    for q8 in 3135...3137 {
        let cylinder = BodyVolume(center: [0, 0.5, -Float(q8) / 256], bottom: 0.3, top: 0.8, radius: 0.25)
        let ray = CombatTrace(bodies: [cylinder], collision: collision)
        #expect((ray.first(from: [0, 0.5, 0], along: [0, 0, -12]) != nil) == (q8 < 3136))
    }
    let near = BodyVolume(center: [1, 0.5, -2], bottom: 0.3, top: 0.8, radius: 0.25)
    let pair = CombatTrace(bodies: [near, body], collision: collision)
    #expect(pair.lock(from: [0, 0.5, 0], yaw: 0, previous: nil, search: AimRules().raise)?.index == 1)
    #expect(pair.lock(from: [0, 0.5, 0], yaw: 0, previous: 0, search: AimRules().raise)?.index == 0)
    #expect(pair.lock(from: [0, 0.5, 9], yaw: 0, previous: nil, search: AimRules().raise)?.index == nil)
}

@Test func combatPursuitRays() {
    // ae9ba34, los.c + main/rng.c, seed 1514. The twelve sectors
    // give 22, 54, 60, 96, 125, 167, 208, 234, 249, 281, 311, 339 degrees.
    let origin: SIMD3<Float> = [-5.5, 0, -146]
    let target: SIMD2<Float> = [0, -5]
    let clear = PursuitTrace(origin: origin, collision: RangeFixture(distance: 5).collision, actors: [])
    let blocked = PursuitTrace(
        origin: origin, collision: RangeFixture(distance: 5, blocked: true).collision, actors: [])
    var approach = CombatRandom(), retreat = CombatRandom(), turn = CombatRandom()
    #expect(clear.heading(to: target, distance: 4096, approach: true, random: &approach) == -239)
    #expect(clear.heading(to: target, distance: 4096, approach: false, random: &retreat) == 1900)
    #expect(approach.rand16() == 19062 && retreat.rand16() == 19062)
    #expect(blocked.wallToPlayer(target))
    // The thin IPD edge lies at Z=512 Q8. 311 degrees reaches 503
    // and ends closer than the 54 degree endpoint. Signed angle -558.
    #expect(blocked.heading(to: target, distance: 12288, approach: true, random: &turn) == -558)
    // The first offset (-14) hits the barrier. Both +/-45 degree rays
    // clear it at 2.5 m. +530 wins over -546 by absolute signed angle.
    var alternate = CombatRandom()
    #expect(blocked.fallback(yaw: 0, distance: 10240, random: &alternate) == 530)
    #expect(alternate.rand16() == 5993)
    let other = ActorCylinder(point: [-5.5, -147], bottom: 0, top: 0.8, radius: 0.2)
    let actor = PursuitTrace(origin: origin, collision: blocked.collision, actors: [other])
    #expect(actor.blocked(yaw: 0, distance: 4096))
    #expect(!actor.wallToPlayer(target))
}

@Test func combatDetectionAndPatrol() {
    // func_8006FD90, MAP2_S00 daylight pair (12288,16384), exponent 2.
    let senses = GroanerSenses(.map2S00, light: .day)
    for (angle, limit) in [(0, 7), (1024, 4), (-1024, 4), (2048, 3)] {
        for delta in [-1, 0, 1] {
            let detected = senses.detect(
                distance: limit * 4096 + delta * 64, turn: angle,
                noise: 0, wall: false)
            #expect(detected == (delta <= 0))
        }
    }
    // func_80070360. 200 * 2457 >> 12 = 119. Equality is silent.
    #expect(senses.detect(distance: 118 * 256, turn: 2048, noise: 200, wall: true))
    #expect(!senses.detect(distance: 119 * 256, turn: 2048, noise: 200, wall: true))
    let fixture = RangeFixture(distance: 15)
    var dog = fixture.scene.dogs[0]
    var random = CombatRandom()
    var time = NativeSteps()
    func tick(_ distance: Float) {
        dog.advance(
            time.next(), towards: dog.position - [0, 0, distance], awake: true, canAttack: true,
            collision: fixture.collision, random: &random)
    }
    tick(15)
    #expect(dog.phase == .chase)
    tick(15)
    #expect(dog.phase == .patrol && dog.sample.next == 371)
    tick(15)
    for _ in 4...60 { tick(3) }
    #expect(dog.phase == .patrol && dog.playback.linking)
    tick(3)  // The 2/s walk blend is complete. The next poll is t=63.
    #expect(dog.phase == .patrol && dog.sample.frame == 371)
    tick(3)
    #expect(dog.phase == .patrol)
    tick(3)
    #expect(dog.phase == .chase && dog.sample.next == 363)
}

@Test func combatGroupSpacing() {
    // Q12(1.2) in Groaner_ControlRunForward lies between Q6 76 and 77. The table takes the root of 77 squared for 76.
    let f = RangeFixture(distance: 1)
    var time = NativeSteps()
    for units in [77, 78] {
        var dog = f.scene.dogs[0]
        var random = CombatRandom()
        for _ in 0..<2 {
            dog.advance(
                time.next(), towards: dog.position - [0, 0, Float(units) / 64], awake: true, canAttack: false,
                collision: f.collision, random: &random)
        }
        #expect(dog.phase == (units == 77 ? .circle : .chase))
    }
}

@Test func combatFootstepNoise() {
    var f = RangeFixture(distance: 15)
    var contacts = [[Int]]()
    for tick in 1...125 {
        f.advance(1, controls: [.right])
        if let step = f.scene.spatial.first(where: { $0.cue == .concrete }) {
            contacts.append([tick, f.player.locomotion?.contact.key ?? -1, Int(f.scene.noise), step.fine])
            #expect(step.volume == 24.0 / 256)
        }
    }
    // EUR func_8007B924, low pitch at draws 285 and 409. Two idle
    // actors roll growls until ticks 12 and 30, then only pitch. Three updates
    // of blend then 15 keys/s with floor(t * 4096 / 120) elapsed time.
    #expect(contacts == [[61, 200, 240, 47], [92, 204, 13, 65]])
    f.tap(.attack)
    for _ in 1...100 {
        f.advance(1)
        if f.scene.sound == .attack(.handgun) { break }
    }
    #expect(f.scene.sound == .attack(.handgun))
    for value: UInt8 in [200, 100, 50, 25, 12, 6, 3, 1, 0] {
        #expect(f.scene.noise == value)
        f.advance(1)
    }
}

@Test func combatImpactDuringPursuit() {
    // sharedFunc_800E33DC_2_s00. Flag 10 survives the windup.
    // 100 HP plus one Q12 unit preserves the attack. Exactly 100 cancels it.
    var f = RangeFixture(distance: 1)
    f.advance(2)
    var dog = f.scene.dogs[0]
    #expect(dog.phase == .windup && dog.hasDetectedPlayer)
    dog.hit(damageQ12: 110 * 4096 - 1, heading: .pi)
    #expect(dog.phase == .windup)
    dog.hit(damageQ12: 1, heading: .pi)
    #expect(dog.phase == .fall && !dog.attacking)

    // The impact vector, when nonzero, overrides Harry's heading.
    let stats = GroanerStats(healthQ12: 210 * 4096, speedQ12: 4096)
    var resting = Groaner(.zero, collision: f.collision, stats: stats)
    resting.hit(damageQ12: 70 * 4096, heading: .pi, impulse: [1, 0, 0])
    #expect(resting.side == .left && resting.phase == .recoil)
    var random = CombatRandom()
    resting.hit(damageQ12: 1, heading: .pi, impulse: [0, 1, 0])
    var time = NativeSteps()
    resting.advance(
        time.next(), towards: [0, 0, -1], awake: true, canAttack: true, collision: f.collision, random: &random)
    // Incoming Y is -4096. C divides by 4915 with truncation, adds
    // gravity before the signed position shift and clamps only below the floor.
    let expected: Float = 26.0 / 4096
    #expect(abs(resting.position.y - expected) < 0.000001)
}

// ae9ba34 EUR. Isolated ray.c 150–205, 525–689, 717–830 and
// collision.c Collision_HitAlphaGet. GTE MAC12 and GPF12 use signed
// products >> 12, SquareRoot0 uses floor(sqrt). PS1 Q8 start (0,-256,0),
// offset (0,0,3072), inner radius 64. Geometry precedes slots 0 and 1.
// Combat_AttackUpdate 579–607 rolls damage only on an actor. A steady
// 100 HP shot with seed 1514 consumes 1918,2814,2436 then damage draw
// 3555, so Combat_HitApply 1292 yields 100 * ((18432 - 3555) / 4).
@Test func combatRayContacts() throws {
    let origin = SIMD3<Float>(0, 1, 0)
    let street = CombatRay.Object.street(chunk: 0, shape: 0)
    func target(_ z: Float) -> BodyVolume {
        BodyVolume(center: [0, 1, z], bottom: 0, top: 2, radius: 0.25)
    }
    func check(
        _ wall: StreetBarrier?, _ object: CombatRay.Object, _ distance: Int,
        far: Float = -7, near: Float = -4
    ) throws {
        let map = MapScene(
            opening: nil, media: nil, cheryl: nil, cameraZones: [],
            barriers: wall.map { [$0] } ?? [], foliage: nil, location: .opening,
            batches: [], instances: 0)
        let trace = CombatTrace(bodies: [target(far), target(near)], collision: TownCollision(map: map))
        let hit = try #require(trace.contact(from: origin, along: [0, 0, -12]))
        #expect(hit.object == object)
        #expect(hit.distance == distance)
        #expect(hit.point * 256 == SIMD3<Float>(0, 256, -Float(distance)))
        var stream = CombatRandom()
        let hits = stream.fire(
            weapon: .handgun, ray: GunRay(origin: origin, yaw: 0, pitch: 1024),
            aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 8192]), trace: trace)
        switch object {
        case .street:
            #expect(hits.isEmpty)
            #expect(stream.randomQ12() == 3555)
        case .actor(let index):
            try #require(hits.count == 1)
            #expect(hits[0].index == index && hits[0].point == hit.point)
            #expect(hits[0].damage == 371900)
        }
    }

    try check(nil, .actor(1), 960)
    try check(nil, .actor(0), 960, far: -4)
    try check(nil, .actor(1), 0, near: 0)
    for x in 63...65 {
        let point = SIMD2<Float>(Float(x) / 256, -2)
        let post = StreetBarrier(start: point, end: point, radius: 0.25, height: 2)
        try check(post, x == 63 ? street : .actor(1), x == 63 ? 501 : 960)
    }
    for y in 255...257 {
        let wall = StreetBarrier(start: [-1, -2], end: [1, -2], radius: 0, height: Float(y) / 256)
        try check(wall, y < 256 ? .actor(1) : street, y < 256 ? 960 : 512)
    }
    try check(StreetBarrier(start: [-1, -3.75], end: [1, -3.75], radius: 0, height: 1), street, 960)

    // At half-width a sloped edge rises from 128 to 384, exactly 256.
    var ray = try #require(CombatRay(from: origin, along: [0, 0, -12]))
    ray.test(start: [-256, -128, 512], end: [256, -384, 512], radius: 0, object: street)
    #expect(ray.hit?.point == [0, 1, -2])
    var cap = try #require(CombatRay(from: [0, 2, 0], along: [0, -3, -12]))
    cap.test(BodyVolume(center: [0, 0.5, -4], bottom: 0, top: 1, radius: 0.25), index: 0)
    #expect(cap.hit?.distance == 960)
    #expect(cap.hit?.point == SIMD3<Float>(0, 256, -1023) / 256)
    #expect(CombatRay(from: origin, along: [0, -2, 0]) == nil)
}

// ray.c 435–524. One IPD cell, five coincident posts. Types 0 and
// 12 are transparent. Two solid posts tie in reverse record order.
// A fifth post uses trigger 1 rather than the map's default bit 0.
@Test func combatRayGrid() throws {
    let h = 0x54
    var data = Data(count: h + 128)
    func write(_ p: Int, _ value: Int) {
        data[h + p] = UInt8(truncatingIfNeeded: value)
        data[h + p + 1] = UInt8(truncatingIfNeeded: value >> 8)
    }
    data[h + 11] = 5
    write(24, 48)
    write(28, 512)
    data[h + 30] = 1
    data[h + 31] = 1
    write(32, 100)
    write(36, 5)
    write(40, 108)
    for (i, flags) in [0, 12, 1, 8, 257].enumerated() {
        let p = 48 + i * 10
        write(p, flags)
        write(p + 2, 256)
        write(p + 4, -512)
        write(p + 6, 256)
        write(p + 8, 64)
    }
    write(104, 5)
    data.replaceSubrange(h + 108..<h + 113, with: [0, 1, 4, 3, 2])
    let grid = try IPDRayGrid(data)
    let map = MapScene(
        opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: grid.barriers,
        rayGrids: [grid], foliage: nil, location: .opening, batches: [], instances: 0)
    var arena = TownCollision(map: map)
    for (flags, index) in [(1, 3), (2, 4), (3, 4)] {
        arena.surfaces = flags
        var ray = try #require(CombatRay(from: [0, 1, -1], along: [2, 0, 0]))
        arena.traceStreet(&ray)
        #expect(ray.hit?.object == .street(chunk: 0, shape: index))
        // gpu.h gte_ldR13R21 negates packed 0x00001000. R21
        // becomes -1, so the Q8 side is -1 and the chord length
        // truncates to 63. Isolated func_8006EB8C returns 193.
        #expect(ray.hit?.distance == 193)
        #expect(ray.hit?.point == SIMD3<Float>(193, 256, -256) / 256)
    }
    write(104, 6)
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }
    write(104, 5)
    data[h + 108] = 5
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }
    data[h + 108] = 0
    write(106, 1)  // Ending surface offset exceeds the empty LUT.
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }
    write(38, 1)
    write(44, 115)
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }  // Surface 0 is absent.
}

// ae9ba34 EUR. Isolated combat.c 698–772, Combat_AttackHitLineUpdate
// and Combat_MeleeHitCheck. The first active pose initializes both ends
// of the sweep (861–881). Signed Q12 math, rounded host sine/atan2,
// floor horizontal sqrt and floor(sqrt(mantissa * 262144)) for SQRT.
// HitApply records slot and point. Ray_GeomTraceGet in the reference
// checks the end Z against a transverse plane. SHR uses the street ray.
// Native hand (0,-4096,0), yaw 0, pitch 1024, inner radius 512,
// box Y -4608...-3584. Expected points below use SHR axes in Q12.
@Test func combatPipeSweep() throws {
    func body(_ x: Int, _ z: Int, down: Int = 0) -> BodyVolume {
        BodyVolume(
            center: SIMD3<Float>(Float(x), Float(4096 - down), -Float(z)) / 4096,
            bottom: Float(3584 - down) / 4096, top: Float(4608 - down) / 4096,
            radius: 0.125, baseY: -Float(down) / 4096)
    }
    let open = RangeFixture(distance: 2).collision
    func scene(_ bodies: [BodyVolume], wall: Int? = nil) -> CombatTrace {
        guard let wall else { return CombatTrace(bodies: bodies, collision: open) }
        let z = -Float(wall) / 4096
        let edge = StreetBarrier(start: [-2, z], end: [2, z], radius: 0, height: 2)
        let map = MapScene(
            opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: [edge],
            foliage: nil, location: .opening, batches: [], instances: 0)
        return CombatTrace(bodies: bodies, collision: TownCollision(map: map))
    }

    // weapon_data.c 30, 40, 50. Offsets relative to 637, 584, 614.
    for (attack, first, last) in [(MeleeSweep.Attack.light, 7, 11), (.heavy, 12, 18), (.chained, 5, 8)] {
        func step(
            _ swing: inout MeleeSweep, _ offset: Int, _ trace: CombatTrace, x: Float = 0,
            axis: SIMD3<Float> = [0, 0, -1]
        ) -> MeleeSweep.Impact? {
            let hand = SIMD3<Float>(x, 1, 0)
            return swing.advance(
                attack, offset: offset, player: .zero, hand: hand,
                tip: hand + axis, trace: trace)
        }
        func strike(_ trace: CombatTrace) -> MeleeSweep.Impact? {
            var swing = MeleeSweep()
            // No sweep from a hand pose outside the active window.
            #expect(step(&swing, first - 1, trace, x: -1) == nil)
            let hit = step(&swing, first, trace)
            if let hit {
                #expect(hit.sample == 1)
                #expect(swing.finished)
                #expect(step(&swing, first + 1, trace) == nil)
            }
            return hit
        }

        // At the last key only the first poll can hit. A miss there
        // retires the swing even when another tick repeats that key.
        let empty = scene([])
        let center = scene([body(0, 3072)])
        var lastChance = MeleeSweep()
        #expect(step(&lastChance, last - 1, empty) == nil)
        #expect(step(&lastChance, last, center)?.mask == 1)
        var miss = MeleeSweep()
        #expect(step(&miss, last, empty) == nil)
        #expect(miss.finished)
        #expect(step(&miss, last, center) == nil)
        #expect(step(&miss, last + 1, center) == nil)
        // Combat_AttackUpdate clamps a first update beyond the end into the window,
        // so it still checks once. The C gives one check of four lines there.
        var late = MeleeSweep()
        #expect(step(&late, last + 1, center)?.mask == 1)
        #expect(late.finished)
        #expect(step(&late, last + 1, center) == nil)

        // Both reach edges, lateral tangency and a corner where the
        // two squared distances truncate separately before addition.
        for (z, expected) in [(-921, 409), (-920, 408), (4607, -4094), (4608, -4094)] {
            let hit = try #require(strike(scene([body(0, z)])))
            #expect(hit.mask == 1)
            #expect(hit.contacts[0].point * 4096 == SIMD3<Float>(0, 4096, Float(expected)))
        }
        for target in [body(0, -922), body(0, 4609), body(1332, 3072), body(1219, 4423)] {
            #expect(strike(scene([target])) == nil)
        }
        let side = try #require(strike(scene([body(1331, 3072)])))
        #expect(side.contacts[0].point * 4096 == [818, 4096, -3032])
        let corner = try #require(strike(scene([body(1219, 4422)])))
        #expect(corner.contacts[0].point * 4096 == [889, 4096, -4029])
        let drop = attack == .heavy ? 921 : 1536
        let low = try #require(strike(scene([body(0, 3072, down: drop)])))
        let expected: SIMD3<Float> = attack == .heavy ? [0, 3687, -3015] : [0, 3072, -3038]
        #expect(low.contacts[0].point * 4096 == expected)
        #expect(strike(scene([body(0, 3072, down: drop + 1)])) == nil)

        // The second point incorporates the first conversion. The
        // geometry rays end at Z 2560 and 2688, respectively.
        let pair = [body(0, 3072), body(0, 3200)]
        let both = try #require(strike(scene(pair)))
        #expect(both.mask == 3)
        #expect(both.contacts.map(\.index) == [0, 1])
        #expect(both.contacts.map { $0.point * 4096 } == [[0, 4096, -2970], [0, 4608, -2969]])
        #expect(strike(scene(pair, wall: 2048)) == nil)
        #expect(strike(scene(pair, wall: 2640))?.mask == 1)
        #expect(strike(scene(pair, wall: 2800))?.mask == 3)
        // The first candidate misses the box. Its ray still moves the
        // second endpoint from (0,2560) to (450,2827) in XZ.
        let offAxis = [body(1536, 2816), body(0, 3072)]
        #expect(strike(scene(offAxis))?.mask == 2)
        #expect(strike(scene(offAxis, wall: 2640)) == nil)
        // Q8 tip displacement (0,106,256) gives a pitch of 768.
        var sloped = MeleeSweep()
        let downward = try #require(
            step(
                &sloped, first, scene([body(0, 3200, down: 1536)]),
                axis: [0, -106.0 / 256, -1]))
        #expect(downward.contacts[0].point * 4096 == [0, 2960, -2743])

        for sample in 1...4 {
            var moving = MeleeSweep()
            let x = sample * 2048 - 4096
            let trace = scene([body(x, 3072)])
            #expect(step(&moving, first, trace, x: -1) == nil)
            let hit = try #require(step(&moving, first + 1, trace, x: 1))
            #expect(hit.sample == sample && hit.mask == 1)
            #expect(hit.contacts[0].point * 4096 == SIMD3<Float>(Float(x), 4096, -2970))
        }
        var moving = MeleeSweep()
        let staggered = scene([body(2048, 3072), body(0, 3072)])
        #expect(step(&moving, first, staggered, x: -1) == nil)
        let earlier = try #require(step(&moving, first + 1, staggered, x: 1))
        #expect(earlier.sample == 2 && earlier.mask == 2)
        #expect(step(&moving, first + 2, staggered, x: 0.5) == nil)

        var turning = MeleeSweep()
        let diagonal = scene([body(2304, 2304)])
        #expect(step(&turning, first, diagonal) == nil)
        let arc = try #require(step(&turning, first + 1, diagonal, axis: [1, 0, 0]))
        #expect(arc.sample == 2 && arc.mask == 1)
        #expect(arc.contacts[0].point * 4096 == [2099, 4096, -2099])
    }
}
