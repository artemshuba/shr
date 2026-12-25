import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Thirty swipes at Harry, one from each key of the walk, two seconds each.
///
/// EUR stalker.c, chara/combat.c 104–940 and 1172–1945, chara/anim.c,
/// collision/los.c and view/vw_calc.c at ae9ba34, compiled for the host as
/// MAP7_S02 with the PAL CLD2.ANM, its animation rows and the weapon table.
/// Each update clears the ticked flag, runs Stalker_Update and then
/// Combat_AttackCleanup, like Game_NpcUpdate. Seed 1514 plus the walk key.
/// Another enemy holds Harry, so the Stalker always swipes. Stubs: flat
/// ground without walls, sound, and blood, so its random draws are absent.
/// Rounded sine and arctangent, floored square root, the SQRT table of the
/// PAL disc. The PAL poll gates what PursuitReplay lists.
private struct SwipeReplay {
    static let keys = 477...506
    static let cases = [
        Self(player: [0, 0, 3600]),
        Self(player: [0, 0, 3000], yaw: 300),
        Self(player: [0, 0, 2400], yaw: -200),
        Self(player: [0, 0, 3300], walk: [0, 3000]),
        Self(player: [0, 0, 3300], walk: [0, 9000]),
        Self(player: [0, 0, 3400], walk: [5000, 0]),
        Self(player: [0, 0, 3400], walk: [-4000, -2000], yaw: 600),
        Self(player: [0, 3300, 3200]),
        Self(player: [0, -3300, 3200]),
        Self(player: [0, 0, 3600], walk: [900, -3000], yaw: -900),
        Self(player: [0, 0, 3400], dies: 2250),
    ]

    var player: SIMD3<Int>
    /// Harry's native X/Z speed.
    var walk = SIMD2<Int>.zero
    var yaw = 0
    /// Q12 seconds.
    var dies = Int.max

    struct Tally {
        var check: UInt32 = 0
        /// Swipes and hits by the entry that a swipe starts from.
        var swipes = Array(repeating: 0, count: 5), hits = Array(repeating: 0, count: 5)
    }

    func run(hz: Int, assets: StalkerAssets, collision: TownCollision) -> Tally {
        var tally = Tally()
        for key in Self.keys {
            let result = swipe(from: key, hz: hz, assets: assets, collision: collision, check: &tally.check)
            guard let entry = result.entry else { continue }

            tally.swipes[entry] += 1
            if result.damage > 0 { tally.hits[entry] += 1 }
        }
        return tally
    }

    private func swipe(
        from key: Int, hz: Int, assets: StalkerAssets, collision: TownCollision, check: inout UInt32
    ) -> (entry: Int?, damage: Int) {
        var random = CombatRandom(seed: UInt32(1514 + key))
        var stalker = StalkerControl(yaw: yaw, spawn: .hunting, assets: assets)
        stalker.state = .chase
        stalker.speed = 2000
        stalker.clock = StalkerClock(
            StalkerPlayback(starting: .walk, keys: Self.keys, loops: true, key: key, fraction: 1000))
        var foresight = StalkerForesight(), swipe = StalkerSwipe()
        var p = SIMD3<Int>.zero, reach = 0, top: Float = 0
        var phase = 0, damage = 0
        var entry: Int?

        for tick in 0..<(hz * 2) {
            let now = tick * 4096 / hz, dt = ((tick + 1) * 4096) / hz - now
            phase += 25
            let poll = phase >= hz
            let harry = player &+ [(walk.x * now) >> 12, 0, (walk.y * now) >> 12]
            if poll { phase -= hz }
            let step = CombatStep(delta: dt, control: poll ? 164 : 0)
            foresight.follow([harry.x, harry.z], step: step)

            var swiped = false
            let view = StalkerView(
                point: harry, yaw: 0, lead: foresight.lead, noise: 0, light: .day, alive: now < dies, protected: false,
                held: true, step: step)
            let probe = WallProbe(walls: [], from: [p.x, p.z], player: [harry.x, harry.z])
            stalker.pursue(
                view, from: p, probe: probe, random: &random, hidden: { false }, onScreen: { true },
                cry: { cry, _ in if cry == .attack { swiped = true } })
            let offset = stalker.travel(delta: dt, gravity: (dt * 40141) >> 12)
            p = stalker.integrate(at: p, move: CombatMove(offset: offset, height: 0, material: 1))
            stalker.clock.advance(delta: dt, speed: stalker.speed, assets: assets)

            let clock = stalker.clock
            // A swipe that waits for the end of a stride enters on its first key.
            if swiped { entry = clock.playback.motion == .finishStride ? 0 : clock.entry }

            let pose = EnemyPose(model: assets.model, sample: clock.playback.sample, position: p, yaw: stalker.yaw)
            let live = (60...65).contains(clock.playback.frame)
            let aim = StalkerSwipe.aim(pose, from: p &+ [0, reach, 0])
            let strike = swipe.advance(
                clock, pose: pose, position: p, reach: reach, eye: CombatSpace.world(p) + [0, top, 0],
                player: now < dies ? .harry(CombatSpace.world(harry)) : nil, collision: collision, poll: poll,
                assets: assets)
            let hurt = strike.map { strike in strike.points.reduce(0) { sum, _ in sum + strike.damage(random: &random) }
            }
            damage += hurt ?? 0

            var row = [
                stalker.state.rawValue, clock.playback.motion.rawValue * 2 + (clock.playback.active ? 1 : 0),
                clock.playback.time, stalker.yaw, p.x, p.z, stalker.speed, stalker.attacking ? 1 : 0,
                live ? aim.yaw : 0, live ? aim.pitch : 0, hurt ?? 0, strike?.points.count ?? 0,
                (strike?.points.count ?? 0) * StalkerSwipe.attack.bloodSize,
            ]
            for i in 0..<MeleeSweep.steps {
                let point = strike.flatMap { i < $0.points.count ? CombatSpace.native($0.points[i]) : nil } ?? .zero
                row += [point.x, point.y, point.z]
            }
            row.append(Int(random.seed))
            for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }

            let hull = StalkerHull(clock, assets: assets)
            if let shape = hull.shape { top = shape.top }
            switch hull.reach {
            case .fixed(let height): reach = height
            case .aim, .unchanged: break
            }
        }
        return (entry, damage)
    }
}

@Test(.needsDisc)
func combatStalkerSwipe() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [UInt32]] = [
        25: [
            0xbfee330b, 0xbeba95ac, 0x8245fbb3, 0xfe59f59a, 0xb4cf78f0, 0x040f2717,
            0x3df3f145, 0x642403ad, 0x83590337, 0x6a0e8b1d, 0xecffdc34,
        ],
        120: [
            0x23363389, 0x90f70313, 0x2670fb28, 0xf72a9993, 0x27c8545a, 0x93179d77,
            0x2de5f47e, 0x5c50cda1, 0x79f679a8, 0x2011f163, 0x597ecac3,
        ],
    ]
    var swipes = Array(repeating: 0, count: 5), hits = swipes
    for hz in [25, 120] {
        let checks = try #require(expected[hz])
        #expect(checks.count == SwipeReplay.cases.count)
        for (i, q) in SwipeReplay.cases.enumerated() {
            let tally = q.run(hz: hz, assets: assets, collision: collision)
            #expect(tally.check == checks[i], "Swipe \(i) at \(hz) Hz")
            for entry in swipes.indices {
                swipes[entry] += tally.swipes[entry]
                hits[entry] += tally.hits[entry]
            }
        }
    }

    // The later a swipe enters, the less of its window fits into the keys
    // that submit the attack. From the last entry it cannot hit at all.
    #expect(swipes == [306, 82, 124, 64, 40])
    #expect(hits == [187, 66, 98, 14, 0])
}

// Combat_MeleeHitCheck casts a ray at Harry before it looks at the claw.
@Test(.needsDisc)
func combatStalkerSwipeWall() throws {
    let assets = try StalkerAssets(TestDisc.library())
    func hits(over height: Float) throws -> Bool {
        let wall = StreetBarrier(start: [-3, -0.4], end: [3, -0.4], radius: 0.02, height: height)
        let collision = try combatStreet(walls: [wall])
        var swipe = StalkerSwipe()
        return (62...65).contains { key in
            let playback = StalkerPlayback(starting: .swipe, keys: 50...69, loops: false, key: key, fraction: 1000)
            let pose = EnemyPose(model: assets.model, sample: playback.sample, position: .zero, yaw: 0)
            return swipe.advance(
                StalkerClock(playback), pose: pose, position: .zero, reach: -2867, eye: [0, 1, 0],
                player: .harry(CombatSpace.world([0, 0, 3400])), collision: collision, poll: true, assets: assets)
                != nil
        }
    }

    #expect(try hits(over: 0.5))
    #expect(try !hits(over: 2.5))
}

// Every contact bleeds in Combat_HitApply. 25 Hz is the original's own count,
// and a higher rate has to stay near it while it adds contacts.
@Test(.needsDisc)
func combatStalkerSwipeBlood() throws {
    let assets = try StalkerAssets(TestDisc.library()), collision = try combatStreet()
    func swipe(hz: Int) -> (contacts: Int, blood: Int) {
        var clock = StalkerClock(StalkerPlayback(starting: .swipe, keys: 50...69, loops: false, key: 50, fraction: 0))
        var swipe = StalkerSwipe(), contacts = 0, blood = 0, phase = 0
        for tick in 0..<(hz * 2) {
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }
            clock.advance(delta: ((tick + 1) * 4096) / hz - tick * 4096 / hz, speed: 0, assets: assets)
            let pose = EnemyPose(model: assets.model, sample: clock.playback.sample, position: .zero, yaw: 0)
            let strike = swipe.advance(
                clock, pose: pose, position: .zero, reach: -2867, eye: [0, 1, 0],
                player: .harry(CombatSpace.world([0, 0, 3400])), collision: collision, poll: poll, assets: assets)
            guard let strike else { continue }

            contacts += strike.points.count
            if strike.bleeds { blood += strike.points.count }
        }
        return (contacts, blood)
    }

    let original = swipe(hz: 25), smooth = swipe(hz: 120)
    #expect(original.contacts == 15 && original.blood == 15)
    #expect(smooth.contacts == 48 && (12...16).contains(smooth.blood), "\(smooth.blood)")
}

/// Strikes on every update.
private struct Striker: CombatEnemy {
    let strike: EnemyStrike

    let blood: BloodSource? = .scratcher
    let position = SIMD3<Float>.zero
    let facing = 0
    let healthQ12 = 4096
    let body = BodyVolume.harry(.zero)
    let cylinder = ActorCylinder.harry(.zero)
    let lowAimPriority = false
    let hasDetectedPlayer = true
    let leaping = false
    let cameraAnchor = CameraAnchor(lift: 0)
    let figure: EnemyFigure? = nil

    mutating func take(_ damage: EnemyDamage) {}

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        strike
    }
}

// Combat_HitApply draws the damage of one contact and then its blood. Harry
// loses the sum at once and turns to the side of the attack.
@Test func combatSlashContacts() throws {
    let collision = try combatStreet()
    let frame = EnemyFrame(
        step: CombatStep(delta: 164, control: 164), player: TownPlayer(collision: collision), collision: collision,
        difficulty: .normal, armed: false, aiming: false, aimTime: 0, target: nil, finisher: nil, noise: 0)
    func outcome(contacts: Int, share: Int) -> (harry: PlayerInjury, field: CombatField) {
        let strike = EnemyStrike(
            attack: StalkerSwipe.attack, points: Array(repeating: [0, 1, 0], count: contacts), share: share,
            sound: .bite)
        var group = CombatEnemyGroup([Striker(strike: strike)])
        var harry = PlayerInjury(), field = CombatField(random: CombatRandom(seed: 1514))
        group.advance(frame, harry: &harry, field: &field)
        return (harry, field)
    }

    // 15 damage at 87.5% to 112.5%, a twelfth of it per contact.
    let share = 4096 / 12
    let one = outcome(contacts: 1, share: share), four = outcome(contacts: 4, share: share)
    var random = CombatRandom(seed: 1514)
    let whole = random.damageQ12(15)
    #expect(one.harry.pending == (whole * share) >> 12)
    #expect((4 * one.harry.pending * 7 / 9...4 * one.harry.pending * 9 / 7).contains(four.harry.pending))
    #expect(four.harry.pending != 4 * one.harry.pending)
    #expect(four.harry.attacker == 0 && four.harry.hurtSound == .bite)

    // Without time since the last check there is a draw but no hit.
    let none = outcome(contacts: 1, share: 0)
    #expect(none.harry.attacker == nil && none.field.random.seed == random.seed)

    var harry = four.harry
    let hurt = harry.receive(heading: 2048, changingGait: false)
    #expect(hurt)
    #expect(harry.health == 409600 - 2 * four.harry.pending)
    #expect(harry.animation?.clip.keys == PlayerInjury.reaction(2048).keys)
}

/// What the motor of the drill does while a Stalker swipes at Harry.
enum DrillMotor: CaseIterable {
    case off, running, fading

    func matches(_ gas: GasWeapon) -> Bool {
        switch self {
        case .off: gas.engine == 0 && gas.drill == 0
        case .running: gas.cutting
        // The engine level drops at once. Only the drill's run channel fades.
        case .fading: gas.engine == 0 && gas.drill > 0
        }
    }
}

// ae9ba34 EUR Combat_HitWindowStartGet, combat.c 209–240, and the same function
// at 80089E54 of the PAL BODYPROG. Its switch lists attacks 2, 5, 12, 15, 22 and
// 25 only. Whatever the engine does, attack 48 waits for key 12 of its row in
// weapon_data.c 83. The Stalker submits it on keys 60–65, some of which come
// earlier than that, so a window that opened at zero would hit Harry too soon.
@Test(.needsDisc, arguments: DrillMotor.allCases, [25, 120])
func combatEngineLeavesSwipeWindow(_ motor: DrillMotor, hz: Int) throws {
    let windowStart = 12
    let assets = try TestDisc.combatAssets()
    let street = try combatStreet()
    var early = 0, hits = 0

    for seed in UInt32(1514)..<1530 {
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: 0, collision: street)
        var scene = CombatScene(
            collision: street, rig: CombatRig(assets), random: CombatRandom(seed: seed),
            rules: CombatRules(opponents: .stalkers), player: player)
        scene.key(.select(.drill), down: true)
        if motor != .off { scene.key(.aim, down: true) }

        var phase = 0
        for tick in 0..<(hz * 8) {
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }

            // Run the minute out during a swipe, so that the motor fades under it.
            if motor == .fading && scene.gas.cutting && !scene.swipes.isEmpty {
                scene.arms.gas.advance(scene.gas.remaining - 1, weapon: .drill, attackID: 2)
            }

            let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
            scene.tick(
                CombatStep(delta: delta, control: poll ? 164 : 0), player: &player, controls: [], running: false,
                collision: street)

            // The drain of a hold names no attacker, so only a swipe counts as a hit here.
            for (slot, offset) in scene.swipes where motor.matches(scene.gas) {
                let hit = scene.injury.attacker == slot
                if offset < windowStart {
                    early += 1
                    #expect(!hit, "\(motor) \(hz) \(seed) \(tick)")
                } else if hit {
                    hits += 1
                }
            }
        }
    }

    #expect(early > 0 && hits > 0, "\(motor) \(hz) \(early) \(hits)")
}

private extension CombatScene {
    /// The slot of every Stalker that is submitting its swipe, and the keys since the swipe's entry.
    var swipes: [(slot: Int, offset: Int)] {
        enemies.enumerated().compactMap { slot, enemy in
            guard let stalker = enemy as? Stalker else { return nil }

            let playback = stalker.state.clock.playback
            guard playback.active, playback.motion == .swipe, (60...65).contains(playback.frame) else { return nil }

            let first = stalker.assets.tracks[.swipe].keys.lowerBound + stalker.state.clock.entry
            return (slot, playback.frame - first)
        }
    }
}
