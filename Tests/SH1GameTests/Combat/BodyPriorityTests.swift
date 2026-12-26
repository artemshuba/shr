import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// Expected values come from ae9ba34 EUR, compiled for the host. Moves use
// Collision_CharaCollisionSetup, Collision_CollidableCharasGet,
// Collision_MoveOffsetDampen and func_8006A4A8 with their callees, real slots,
// no IPD data and no ceiling triggers. Rays use Ray_TraceSetup, func_8006EE0C
// and func_8006EEB8. That build had a rounded sine and atan2 and a truncated
// root in place of the SDK tables, and SHR agreed with it to the unit. The
// values here follow from the same rules with the tables. Units are native Q12 unless a line says otherwise. The same build
// agreed with SHR on 60,000 random moves with one to four other bodies in
// states 2, 3 and 4, and on 60,000 random rays.

/// A body as the source describes it: state, position, topExtent and outerRadius.
private struct Body {
    let priority: CollisionPriority
    let top, radius: Int
    var at = SIMD3<Int>.zero
    var slowdown = 1638

    static let harry = Body(priority: .normal, top: -6553, radius: 1228)
    static let groaner = Body(priority: .normal, top: -2944, radius: 704)
    static let romper = Body(priority: .normal, top: -3727, radius: 1351)
    static let creeper = Body(priority: .low, top: -942, radius: 532)
    static let scratcher = Body(priority: .low, top: -2826, radius: 1474, slowdown: 2457)
    static let droppingScratcher = Body(priority: .high, top: -2826, radius: 1474, slowdown: 2457)

    var cylinder: ActorCylinder {
        let p = CombatSpace.world(at)
        return ActorCylinder(
            point: [p.x, p.z], bottom: p.y, top: p.y - Float(top) / 4096, radius: Float(radius) / 4096,
            priority: priority, slowdown: slowdown)
    }

    func at(_ x: Int, _ z: Int, y: Int = 0) -> Body {
        var body = self
        body.at = [x, y, z]
        return body
    }
}

private struct Move {
    let mover: Body
    let step: SIMD3<Int>
    let others: [Body]
    let expected: SIMD2<Int>
    let blocked: Bool

    init(_ mover: Body, _ step: SIMD3<Int>, _ others: [Body], _ expected: SIMD2<Int>, blocked: Bool = false) {
        self.mover = mover
        self.step = step
        self.others = others
        self.expected = expected
        self.blocked = blocked
    }

    func check(on street: TownCollision, _ name: String) {
        let result = street.sweep(mover.cylinder, offset: step, actors: others.map(\.cylinder))
        #expect(
            result.offset == SIMD3(expected.x, step.y, expected.y) && result.blocked == blocked,
            "\(name): \(result.offset)")
    }
}

// Harry leaves a Groaner that he overlaps. The edge lies 200 Q8 units behind
// him. At 25 units per step the quotient is exactly -32768 and still clamps to
// zero. At 24 it wraps to 31403. A full-width fraction gives a push of
// 256 for every step below 384.
@Test func combatHitFractionWraps() throws {
    #expect(HitFraction.along(entry: -200, length: 25) == 0)
    #expect(HitFraction.along(entry: -200, length: 24) == 4096)
    #expect(HitFraction.along(entry: -200, length: 13) == 2521)

    let street = try combatStreet()
    for (step, expected) in [(192, 256), (208, 144), (224, 240), (384, 400), (400, 416)] {
        Move(.harry, [0, 0, step], [Body.groaner.at(0, -1280)], [0, expected], blocked: true)
            .check(on: street, "Step \(step)")
    }
}

// The ray starts 63 Q8 units past the centre of a body of radius 64. Distances
// are Q8. Rays of 16 units and more keep zero, shorter ones can wrap.
@Test func combatShortRayWraps() throws {
    let body = BodyVolume(center: [0, 0, 1008.0 / 4096], bottom: 0, top: 2944.0 / 4096, radius: 0.25)
    for (length, distance) in [(288, 0), (256, 0), (240, 15), (192, 12), (128, 1), (96, 0), (48, 3)] {
        let start = CombatSpace.world([0, -1000, 0]), along = CombatSpace.world([0, 0, length])
        var ray = try #require(CombatRay(from: start, along: along))
        ray.test(body, index: 0)
        let hit = try #require(ray.hit)
        #expect(hit.distance == distance, "Length \(length)")
        #expect(hit.point == [0, 63, -Float(distance)] / 256, "Length \(length)")
    }

    // The table takes the root of 17 squared for 16. The ray then points too far, and the centre is out of its reach.
    var stretched = try #require(
        CombatRay(from: CombatSpace.world([0, -1000, 0]), along: CombatSpace.world([0, 0, 272])))
    stretched.test(body, index: 0)
    #expect(stretched.hit == nil)
}

@Test func combatLowerBodiesSlowTheMover() throws {
    let street = try combatStreet()
    let step: SIMD3<Int> = [0, 0, 400]
    let harry = Body.harry
    let cases: [(String, Move)] = [
        ("Head on", Move(harry, step, [.creeper.at(0, 1824)], [0, 240])),
        (
            "Equal state",
            Move(
                harry, step, [Body(priority: .normal, top: -942, radius: 532, at: [0, 0, 1824])],
                [0, 84], blocked: true)
        ),
        ("At 60 degrees", Move(harry, step, [.creeper.at(1600, 928)], [0, 240])),
        ("Beside", Move(harry, step, [.creeper.at(1824, 0)], [0, 400])),
        ("Behind", Move(harry, step, [.creeper.at(0, -1824)], [0, 400])),
        // The reach is both radii and Q12(0.1), inclusive. The root of the
        // distance is short by up to 3 units there.
        ("In reach", Move(harry, [0, 0, 100], [.creeper.at(0, 2172)], [0, 60])),
        ("Out of reach", Move(harry, [0, 0, 100], [.creeper.at(0, 2173)], [0, 100])),
        // Two slowdowns of 0.4 leave less than the minimum of 0.4.
        ("Two Creepers", Move(harry, step, [.creeper.at(-1400, 1400), .creeper.at(1400, 1400)], [0, 159])),
        ("Scratcher", Move(harry, step, [.scratcher.at(0, 2768)], [0, 160])),
        // The heights count in Q12 after the lift of 81. One unit higher
        // Harry is no longer slowed but still touches in Q8.
        ("Just in height", Move(harry.at(0, 0, y: -861), step, [.creeper.at(0, 1824)], [0, 240])),
        ("Just above", Move(harry.at(0, 0, y: -862), step, [.creeper.at(0, 1824)], [0, 334], blocked: true)),
        ("Creeper moves", Move(.creeper, step, [harry.at(0, 1824)], [0, 84], blocked: true)),
    ]
    for (name, move) in cases { move.check(on: street, name) }
}

@Test func combatBodiesPressIntoLowerOnes() throws {
    let street = try combatStreet()
    // The radii add up to 1744. Harry presses in to 1520, 14 Q8 units deeper.
    for distance in [1520, 1696, 1744] {
        Move(.harry, .zero, [.creeper.at(0, distance)], .zero).check(on: street, "Harry at \(distance)")
    }
    Move(.harry, .zero, [.creeper.at(0, 1504)], [0, -48], blocked: true).check(on: street, "Harry too deep")
    for (distance, push) in [(1520, -256), (1696, -96)] {
        Move(.creeper, .zero, [.harry.at(0, distance)], [0, push], blocked: true)
            .check(on: street, "Creeper at \(distance)")
    }

    let cases: [(String, Move)] = [
        ("Groaner", Move(.groaner, [0, 0, 400], [.creeper.at(0, 1200)], [0, 207], blocked: true)),
        (
            "Romper",
            Move(
                .romper, [-200, 0, 300], [.scratcher.at(-1100, 2300), .harry.at(1500, 2300)], [21, -80],
                blocked: true)
        ),
        (
            "Harry",
            Move(
                .harry, [120, 0, 250], [.scratcher.at(1100, 2300), .groaner.at(-900, 1750)], [69, 75],
                blocked: true)
        ),
    ]
    for (name, move) in cases { move.check(on: street, name) }
}

// Collision_CollidableCharasGet drops everything below state 4 from the list
// of a body in state 4. The others still meet that body.
@Test func combatDropIgnoresLowerBodies() throws {
    let street = try combatStreet()
    let fall: SIMD3<Int> = [0, 60, 200]
    let harry = Body.harry.at(0, 1600), high = Body.droppingScratcher.at(0, 0, y: -2000)
    let cases: [(String, Move)] = [
        ("Drop", Move(high, fall, [harry], [0, 200])),
        ("State 2", Move(.scratcher.at(0, 0, y: -2000), fall, [harry], [0, -256], blocked: true)),
        ("Two drops", Move(high, fall, [.droppingScratcher.at(0, 2600, y: -2000), harry], [0, -256], blocked: true)),
        ("Harry", Move(.harry, [0, 0, 400], [.droppingScratcher.at(0, 2768, y: -2000)], [0, 84], blocked: true)),
    ]
    for (name, move) in cases { move.check(on: street, name) }
}

// The states that the enemies set themselves: creeper.c 109, groaner.c 80,
// romper.c 66, air_screamer.c 13694 and hanged_scratcher.c 1570-1581.
@Test(.needsDisc)
func combatEnemyPriorities() throws {
    let disc = try TestDisc.library(), assets = try TestDisc.combatAssets()
    let street = try combatStreet()
    var random = CombatRandom()
    let creeper = Creeper(at: .zero, yaw: 0, difficulty: .normal, assets: try CreeperAssets(disc), random: &random)
    let jack = Romper(at: .zero, yaw: 0, difficulty: .normal, assets: try RomperAssets(disc), random: &random)
    let field = AirField(player: [0, 0, 8192], collision: street, ceilings: AirCeilings([], around: .zero))
    let bird = AirScreamer(.standBite, at: .zero, yaw: 0, field: field, assets: assets, random: &random)
    var scratcher = HangedScratcher(
        overhead: false, at: .zero, yaw: 0, difficulty: .normal, assets: try ScratcherAssets(disc), random: &random)
    #expect(creeper.cylinder.priority == .low && scratcher.cylinder.priority == .low)
    #expect(jack.cylinder.priority == .normal && bird.cylinder.priority == .normal)

    // Harry walks into the real volumes, 40 and 860 units off their origins.
    let walk: [(ActorCylinder, SIMD2<Int>, SIMD2<Int>, Bool)] = [
        (creeper.cylinder, [40, -1744], [0, 224], true), (creeper.cylinder, [40, -1600], [0, 95], true),
        (scratcher.cylinder, [0, -1860], [0, 160], false), (scratcher.cylinder, [1500, -1500], [0, 160], false),
    ]
    for (enemy, start, expected, blocked) in walk {
        let harry = ActorCylinder.harry(CombatSpace.world([start.x, 0, start.y]))
        let result = street.sweep(harry, offset: [0, 0, 400], actors: [enemy])
        #expect(result.offset == [expected.x, 0, expected.y] && result.blocked == blocked, "Harry at \(start)")
    }

    // A released Scratcher is in state 0 from that update on. Before it, Harry pushes the body away.
    scratcher.healthQ12 = 0
    scratcher.state.control = .death
    func update(targeted: Bool) -> SIMD3<Int> {
        let start = scratcher.positionQ12
        _ = scratcher.advance(
            CombatStep(vCount: 317), player: [0, 0, 2000], box: .zero, canAttack: false, targeted: targeted,
            collision: street, others: [], random: &random)
        return scratcher.positionQ12 &- start
    }
    #expect(update(targeted: true) != .zero && scratcher.healthQ12 == 0)
    #expect(update(targeted: false) == .zero && scratcher.healthQ12 == -1)
    #expect(update(targeted: false) == .zero)
}

@Test(.needsDisc)
func combatScratcherDropPriority() throws {
    let street = try combatStreet()
    var random = CombatRandom()
    var scratcher = HangedScratcher(
        overhead: true, at: .zero, yaw: 0, difficulty: .normal, assets: try ScratcherAssets(TestDisc.library()),
        random: &random)
    scratcher.drop = true
    scratcher.state.control = .drop
    scratcher.state.clock.link(.drop)

    // Harry stands inside the outer cylinder all the way down.
    var wasHigh = false, landed = false
    for _ in 0..<240 where !landed {
        let start = scratcher.positionQ12, priority = scratcher.cylinder.priority
        _ = scratcher.advance(
            CombatStep(vCount: 317), player: [0, 0, 1600], box: .zero, canAttack: false, targeted: false,
            collision: street, others: [], random: &random)
        let end = scratcher.positionQ12
        if priority == .high { #expect(end.x == start.x && end.z == start.z) }
        #expect(scratcher.cylinder.priority == (scratcher.airborne ? .high : .low))
        landed = wasHigh && !scratcher.airborne
        wasHigh = wasHigh || priority == .high
    }
    #expect(wasHigh && landed)

    let rest = scratcher.positionQ12
    _ = scratcher.advance(
        CombatStep(vCount: 317), player: [0, 0, 1600], box: .zero, canAttack: false, targeted: false,
        collision: street, others: [], random: &random)
    #expect(scratcher.positionQ12.z < rest.z)
}
