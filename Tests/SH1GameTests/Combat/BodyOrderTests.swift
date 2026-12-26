import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The order in which one body meets two others. ae9ba34 EUR
/// collision/collision.c 443-505 lists the NPC slots first and Harry last.
///
/// The rules come from Collision_CharaCollisionSetup,
/// Collision_CollidableCharasGet and func_8006A4A8 with their callees and
/// Vw_ClampAngleRange, compiled for the host with real slots, no IPD data and
/// no ceiling triggers. That build had a rounded sine and atan2 and a truncated
/// root in place of the SDK tables, and SHR agreed with it to the unit. The
/// placements here were found with the tables. `reversed` is the same query with
/// Harry moved to the front. Units are native Q12, X and Z.
private struct Placement {
    var step = SIMD2<Int>.zero
    let enemy, harry: SIMD2<Int>
    let expected: SIMD2<Int>
    var reversed = SIMD2<Int>.zero

    /// A 704 unit wide, 2944 unit tall actor in collision state 3.
    var bystander: ActorCylinder {
        ActorCylinder(point: Self.world(enemy), bottom: 0, top: 2944.0 / 4096, radius: 704.0 / 4096)
    }

    static func world(_ p: SIMD2<Int>) -> SIMD2<Float> { [Float(p.x), -Float(p.y)] / 4096 }
}

@Test func combatBodyOrder() throws {
    let street = try combatStreet()
    let mover = ActorCylinder(point: .zero, bottom: 0, top: 2944.0 / 4096, radius: 704.0 / 4096)
    let cases = [
        // Push cones that touch at one end. Vw_ClampAngleRange keeps the
        // whole first cone if the second ends where it begins.
        Placement(enemy: [960, 608], harry: [-1312, -768], expected: .zero, reversed: [221, 129]),
        Placement(enemy: [624, -1040], harry: [-928, 1680], expected: .zero, reversed: [116, -211]),
        // Contacts at the same Q4 distance. The first one stays.
        Placement(
            step: [320, 16], enemy: [976, 1184], harry: [1504, 1392], expected: [255, -75], reversed: [231, -78]),
        Placement(
            step: [-96, -112], enemy: [-1232, -768], harry: [-1936, 64], expected: [-1, -48], reversed: [-21, -115]),
    ]

    for (i, q) in cases.enumerated() {
        let harry = ActorCylinder.harry(CombatSpace.world([q.harry.x, 0, q.harry.y]))
        for (actors, offset) in [([q.bystander, harry], q.expected), ([harry, q.bystander], q.reversed)] {
            let result = street.sweep(mover, offset: [q.step.x, 0, q.step.y], actors: actors)
            #expect(
                SIMD2(result.offset.x, result.offset.z) == offset && result.blocked,
                "Placement \(i): \(result.offset)")
        }
    }
}

/// Slot 0 of every case. It stands still and only offers its cylinder.
private struct Bystander: CombatEnemy {
    let cylinder: ActorCylinder

    var blood: BloodSource? { .groaner }
    var position: SIMD3<Float> { [cylinder.point.x, 0, cylinder.point.y] }
    var facing: Int { 0 }
    var healthQ12: Int { 4096 }
    var body: BodyVolume { cylinder.outer }
    var lowAimPriority: Bool { false }
    var hasDetectedPlayer: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 0) }
    var figure: EnemyFigure? { nil }

    mutating func take(_ damage: EnemyDamage) {}

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? { nil }
}

/// One NPC pass with `enemy` in slot 1.
private func pass(_ enemy: any CombatEnemy, _ placement: Placement, on street: TownCollision) -> any CombatEnemy {
    var player = TownPlayer(collision: street)
    let spot = CombatSpace.world([placement.harry.x, 0, placement.harry.y])
    player.resumeOpening(at: OpeningTrack.Key(position: spot, eye: .zero, target: .zero, yaw: 0, projection: 0))
    var group = CombatEnemyGroup([Bystander(cylinder: placement.bystander), enemy])
    var injury = PlayerInjury(location: .town)
    var field = CombatField(random: CombatRandom(seed: 1514))
    let frame = EnemyFrame(
        step: CombatStep(vCount: 317), player: player, collision: street, difficulty: .normal, armed: false,
        aiming: false, aimTime: 0, target: nil, finisher: nil, noise: 0)
    group.advance(frame, harry: &injury, field: &field)
    return group[1]
}

// Every kind through its own update. The C query takes its cylinder and step
// from the first update of an idle slot at the origin. Q12 cylinder (x, z,
// top, radius): Creeper (40, 0, -942, 532), Scratcher (0, 860, -2826, 1474),
// JACK (40, 778, -3727, 1351), Stalker (81, 409, -4300, 655), standing
// bird (0, 0, -5004, 1966).
@Test(.needsDisc)
func combatEnemiesMeetHarryLast() throws {
    let disc = try TestDisc.library(), assets = try TestDisc.combatAssets()
    let street = try combatStreet()
    var random = CombatRandom()

    func check(_ enemy: any CombatEnemy, _ cases: [Placement]) {
        for q in cases {
            let start = CombatSpace.native(enemy.position)
            let end = CombatSpace.native(pass(enemy, q, on: street).position)
            #expect(SIMD2(end.x - start.x, end.z - start.z) == q.expected, "\(type(of: enemy)) beside \(q.enemy)")
        }
    }

    check(
        Creeper(at: .zero, yaw: 0, difficulty: .normal, assets: try CreeperAssets(disc), random: &random),
        [
            Placement(enemy: [1088, -256], harry: [-1136, 240], expected: [-249, 60]),
            Placement(enemy: [464, -992], harry: [-448, 1216], expected: .zero, reversed: [93, -239]),
        ])
    check(
        HangedScratcher(
            overhead: false, at: .zero, yaw: 0, difficulty: .normal, assets: try ScratcherAssets(disc), random: &random),
        [
            Placement(enemy: [-1760, 1888], harry: [1968, -224], expected: [220, -131]),
            Placement(enemy: [1472, 2240], harry: [-1344, -336], expected: .zero, reversed: [192, 169]),
        ])
    let jack = try RomperAssets(disc)
    check(
        Romper(at: .zero, yaw: 0, difficulty: .normal, assets: jack, random: &random),
        [Placement(enemy: [1248, 992], harry: [-2128, 448], expected: .zero, reversed: [253, 37])])
    check(
        Stalker(at: .zero, yaw: 0, spawn: .hunting, difficulty: .normal, assets: try StalkerAssets(disc)),
        [
            Placement(enemy: [-912, 48], harry: [1136, 816], expected: [241, 85]),
            Placement(enemy: [-464, 1264], harry: [992, -1168], expected: .zero, reversed: [-129, 221]),
        ])
    let field = AirField(player: [0, 0, 8192], collision: street, ceilings: AirCeilings([], around: .zero))
    check(
        AirScreamer(.standBite, at: .zero, yaw: 0, field: field, assets: assets, random: &random),
        [
            Placement(enemy: [-2064, 544], harry: [1984, -448], expected: [247, -66]),
            Placement(enemy: [-1888, -288], harry: [2592, 304], expected: .zero, reversed: [-255, -30]),
        ])

    // sharedFunc_800D5F00. A fallen bird on a curb creeps toward the lower
    // floor with a zero radius. 16/4096 s gives a step of (0, 8, -8), and
    // the curb takes back the drop.
    let curb = Placement(
        step: [0, -8], enemy: [112, 2256], harry: [-480, 2288], expected: [-16, 8], reversed: [16, -8])
    var ledge = AirField(
        player: [curb.harry.x, 0, curb.harry.y], collision: try combatStreet(curb: 0.125),
        ceilings: AirCeilings([], around: .zero))
    ledge.others = [curb.bystander]
    var bird = AirScreamer(.standBite, at: [0, -512, 2448], yaw: 0, field: ledge, assets: assets, random: &random)
    bird.control = .grounded
    _ = bird.grounded(ledge, delta: 16, random: &random)
    #expect(bird.positionQ12 == [curb.expected.x, -512, 2448 + curb.expected.y])

    // JACK catches Harry from slot 1. Harry's own query then meets slot 0
    // before JACK. With JACK first he would slide freely by (-203, 966).
    let caught = Placement(
        step: [-203, 966], enemy: [-112, 3504], harry: [0, 1800], expected: .zero, reversed: [-203, 966])
    var leaper = Romper(at: .zero, yaw: 0, difficulty: .normal, assets: jack, random: &random)
    leaper.state.control = .leap
    leaper.state.clock = RomperPlayback(.leap, tracks: jack.tracks, key: 5)
    leaper.state.speed = 6000
    leaper.state.locked = true
    leaper.state.cooldown = true
    let holder = try #require(pass(leaper, caught, on: street) as? Romper)
    #expect(holder.state.control == .pin)
    #expect(holder.state.pinTarget == caught.harry &+ caught.expected)
}
