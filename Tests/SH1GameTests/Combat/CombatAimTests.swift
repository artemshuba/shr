import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test func combatAimSwitch() {
    // The second target is 90 degrees to Harry's right, outside
    // mode 0's 50 degrees but inside the mode 1/2 search.
    var f = RangeFixture(distance: 5, second: [-10.5, -151])
    f.scene.key(.aim, down: true)
    f.advance(80)
    #expect(f.scene.target == 0)
    f.advance(1, controls: [.right])
    #expect(f.scene.target == 1)
    f.advance(80)
    #expect(f.scene.target == 1)
    // PAL default keeps the body still and turns the upper body.
    #expect(abs((f.player.yaw - .pi).wrapped) < 0.001)
    #expect(abs(f.scene.twist - .pi * 0.1875) < 0.001)
    f.advance(1, controls: [.left])
    #expect(f.scene.target == 0)
    f.advance(80)
    #expect(abs((f.player.yaw - .pi).wrapped) < 0.001)
}

@Test func combatTorsoDirections() {
    #expect(PlayerInjury.reaction(0).keys == 737...751)
    #expect(PlayerInjury.reaction(512).keys == 777...789)
    #expect(PlayerInjury.reaction(2048).keys == 718...732)
    #expect(PlayerInjury.reaction(-1024).keys == 758...770)
}

@Test func combatPipeChain() {
    // Player 2781–2784, 3200–3235. The light row begins at 637 on
    // t=36. The second press generates two tap bits at the next polls.
    // Upper control reads the previous key in 642..<648. At 648 the link
    // starts, and the next step reaches 614.
    for (press, keys, chains) in [
        (53, [640, 641], false), (58, [641, 642], true),
        (68, [642, 643], true), (96, [647, 648], true),
        (101, [648, 649], false),
    ] {
        var f = RangeFixture(distance: 1)
        f.tap(.select(.pipe))
        f.tap(.attack)
        f.advance(press - 1)
        f.scene.key(.attack, down: true)
        f.advance(1)
        f.scene.key(.attack, down: false)
        let poll = press * 25 / 120
        let incoming = [1, 2].map { offset -> Int in
            let sample = ((poll + offset) * 120 + 24) / 25
            let elapsed = (sample - 1) * 4096 / 120 - 36 * 4096 / 120
            return 637 + elapsed * 20 / 4096
        }
        #expect(incoming == keys)
        f.advance(102 - press)
        #expect(f.scene.upper.frame == 648 && f.scene.upper.next == 649)
        f.advance(1)
        if !chains {
            #expect(f.scene.upper.frame == 648)
            f.advance(6)
            #expect(f.scene.upper.frame == 649)
        } else {
            #expect(f.scene.upper.frame == 648 && f.scene.upper.next == 614)
            f.advance(1)
            #expect(f.scene.upper.frame == 614)
            f.advance(38)
            let first = 210 * 4096 - 304640
            #expect(f.scene.dogs[0].healthQ12 == first)
            f.advance(1)
            #expect(f.scene.upper.frame == 619)
            #expect(f.scene.dogs[0].healthQ12 == first - 202450)
        }
    }
}

@Test func combatOuterContact() throws {
    // At rest each Q8 radius is truncated separately. Correct by at
    // most 16 units per update even at deep overlap (collision.c:2393).
    let street = try combatStreet()
    let harry = ActorCylinder.harry(.zero)
    let dog = ActorCylinder(point: [0.2, 0], bottom: 0.2, top: 1.1, radius: 0.14)
    #expect(street.sweep(dog, offset: .zero, actors: [harry]).offset == [256, 0, 0])
    #expect(street.sweep(harry, offset: .zero, actors: [dog]).offset == [-256, 0, 0])
    let overhead = ActorCylinder(point: [0.2, 0], bottom: 1.63, top: 2, radius: 0.14)
    #expect(street.sweep(overhead, offset: .zero, actors: [harry]).offset == .zero)
}

// ae9ba34 EUR, func_8005CD38 and player_control.c 3861, 4436.
// Q6 ranges 320 and floor(sqrt(2 * 64²)) = 90. The second actor
// lies behind the 3 m centre. Its rise equals the truncated planar
// range, so ratan2(90, -90) = 1536. The first has zero bearing error.
@Test func combatForwardSearch() {
    let rules = AimRules(extraAutoAiming: false)
    let origin: SIMD3<Float> = [-5.5, 0.5, -146]
    let actors = [aimBody(origin + [0, 0, -5]), aimBody(origin + [1, 90.0 / 64, -1])]
    let straight = AimLock(index: 0, pitch: 1024)
    let near = AimLock(index: 1, pitch: 1536)
    for blocked in [false, true] {
        let trace = CombatTrace(bodies: actors, collision: RangeFixture(distance: 5, blocked: blocked).collision)
        #expect(trace.lock(from: origin, yaw: 0, previous: nil, search: rules.raise) == (blocked ? near : straight))
        #expect(trace.lock(from: origin, yaw: 0, previous: nil, search: rules.attack(.pipe)) == near)
        #expect(trace.lock(from: origin, yaw: 0, previous: 0, search: rules.attack(.pipe)) == straight)
    }

    // Existing arena rig faces +Z. At the first simulation tick mode 0
    // favours 135° over 180°, while mode 4 favours the actor straight ahead.
    for extra in [false, true] {
        var f = RangeFixture(distance: 5, second: [-6.5, -150])
        f.scene.aimRules.extraAutoAiming = extra
        f.scene.key(.aim, down: true)
        f.advance(1)
        #expect(f.scene.target == (extra ? 1 : 0))
    }
    var pipe = RangeFixture(distance: 5, second: [-6.5, -150])
    pipe.tap(.select(.pipe))
    pipe.tap(.attack)
    pipe.advance(1)
    #expect(pipe.scene.target == nil)
    for _ in 0..<50 where pipe.scene.phase == .raising { pipe.advance(1) }
    #expect(pipe.scene.phase == .swing && pipe.scene.target == 1)
}

// ae9ba34 EUR, Utils 194–396, groaner.c 278, 972–1013. A zero-health
// slot survives ControlDeath while targeted. Releasing it writes -1.
@Test func combatLockLifetime() {
    let collision = RangeFixture(distance: 4).collision
    let search = AimRules().raise
    let origin: SIMD3<Float> = [-5.5, 0.5, -146]
    for q6 in 639...641 {
        let body = aimBody(origin + [0, 0, -Float(q6) / 64])
        let trace = CombatTrace(bodies: [body], collision: collision)
        #expect(trace.lock(from: origin, yaw: 0, previous: nil, search: search)?.index == (q6 <= 640 ? 0 : nil))
    }
    let wall = RangeFixture(distance: 4, blocked: true).collision
    let covered = CombatTrace(bodies: [aimBody(origin + [0, 0, -4])], collision: wall)
    #expect(covered.lock(from: origin, yaw: 0, previous: nil, search: search) == nil)
    #expect(covered.lock(from: origin, yaw: 0, previous: 0, search: search) == AimLock(index: 0, pitch: 1024))

    let tied = CombatTrace(bodies: [aimBody([-1, 0, -4]), aimBody([1, 0, -4])], collision: collision)
    #expect(tied.lock(from: .zero, yaw: 0, previous: nil, search: search)?.index == 0)
    let fallen = CombatTrace(bodies: tied.bodies, collision: collision, flagged: [0])
    #expect(fallen.lock(from: .zero, yaw: 0, previous: nil, search: search)?.index == 1)

    var random = CombatRandom()
    var dog = Groaner([0, 0], collision: collision, stats: GroanerStats(healthQ12: 4096, speedQ12: 4096))
    dog.hit(damageQ12: 4096, heading: .pi)
    var time = NativeSteps()
    func step(locked: Bool) {
        dog.advance(
            time.next(), towards: [0, 0, -2], awake: true, canAttack: false,
            collision: collision, random: &random, targeted: locked)
    }
    func selected() -> Int? {
        let trace = CombatTrace(enemies: [.groaner(dog)], collision: collision) { _ in aimBody([0, 0, -2]) }
        return trace.lock(from: .zero, yaw: 0, previous: 0, search: search)?.index
    }
    for _ in 0..<151 { step(locked: true) }
    #expect(dog.lowAimPriority && dog.healthQ12 == 0)
    step(locked: true)
    #expect(!dog.lowAimPriority && dog.phase == .dying)
    step(locked: true)
    #expect(dog.healthQ12 == 0 && selected() == 0)
    step(locked: false)
    #expect(dog.healthQ12 == -1 && selected() == nil)
    step(locked: true)
    #expect(dog.healthQ12 == -1)
}

// ae9ba34 EUR player_control.c 2885, 3682, 3730, 3861, 4436.
// The SDK truncates the constants. Use 30°, 45°, 60° and 135°
// probes away from ratan2 table rounding, and exact Q6 axial distances.
@Test func combatAimEnvironment() {
    let arena = RangeFixture(distance: 6).collision
    #expect(AimRules().extraAutoAiming)
    for dark in [true, false] {
        for extra in [true, false] {
            let rules = AimRules(extraAutoAiming: extra, dark: dark)
            func visible(_ search: AimRules.Search, _ point: SIMD3<Float>) -> Bool {
                let trace = CombatTrace(bodies: [aimBody(point)], collision: arena)
                return trace.lock(from: .zero, yaw: 0, previous: nil, search: search, reference: 0) != nil
            }
            #expect(visible(rules.raise, [0, 0, -2]))
            #expect(visible(rules.raise, [0, 0, -4]) == !dark)
            #expect(visible(rules.raise, [1.73, 0, -1]) == !extra)
            #expect(visible(rules.raise, [1, 0, -1]))
            #expect(visible(rules.moved, [1, 0, -1.73]) == !dark)
            #expect(visible(rules.moved, [0, 0, -3]))
            #expect(visible(rules.moved, [0, 0, -3.015625]) == !dark)
            #expect(visible(rules.sustained, [1, 0, -1]))
            #expect(!visible(rules.sustained, [1.73, 0, -1]))
            for sign in [-1, 1] {
                let side = rules.change(sign)
                let x = Float(sign)
                #expect(visible(side, [x, 0, -1]))
                #expect(!visible(side, [-x, 0, -1]))
                #expect(visible(side, [x, 0, 1]) == !dark)
                #expect(visible(side, [x, 0, -4]) == !dark)
            }
            #expect(visible(rules.attack(.handgun), [0, 0, -5]) == !dark)
            #expect(visible(rules.attack(.shotgun), [0, 0, -4]))
            #expect(visible(rules.attack(.pipe), [0, 0, -3]) == !dark)
            var f = RangeFixture(distance: 4)
            f.scene.aimRules = rules
            f.scene.key(.aim, down: true)
            f.advance(1)
            #expect(f.scene.target == (dark ? nil : 0))
        }
    }
    // func_8005D50C. The second bearing is 14°, the third 27°.
    // The third is within 20° of the second, but outside the first.
    let trace = CombatTrace(
        bodies: [
            aimBody([0, 0, -6]), aimBody([1, 0, -4]),
            aimBody([1, 0, -2]), aimBody([0, 1, -1]),
        ], collision: arena)
    #expect(trace.refine(0, from: .zero) == AimLock(index: 1, pitch: 1024))
}

// ae9ba34 EUR func_8007F95C, Math_Distance2dCheck. Relative yaw
// probes rotate Harry rather than quantizing the target direction.
// u16(error + 1023) < 2303 admits -1023 through +1279 inclusive.
@Test func combatFinisherSelection() {
    let arena = RangeFixture(distance: 4).collision
    let stats = GroanerStats(healthQ12: 165 * 4096, speedQ12: 4096)
    var first = Groaner([0, -0.75], collision: arena, stats: stats)
    var second = Groaner([0, -0.5], collision: arena, stats: stats)
    second.hit(damageQ12: 80 * 4096, heading: 0)
    func select(
        _ distance: Int = 3072, height: Int = 0, angle: Int = 0,
        gait: Bool = false, gun: Bool = false, hold: Bool = false
    ) -> FinishingMove? {
        FinishingMove.select(
            from: [0, Float(height) / 4096, 0], yaw: -Float(angle) * .pi / 2048,
            changingGait: gait, aimedGun: gun, held: hold, enemies: [.groaner(first), .groaner(second)]
        ) { dog in
            // Deliberately offset the box and lift its centre above the height gate.
            aimBody([0, 1, -Float(distance) / 4096 + (dog.point.y + 0.75)])
        }
    }
    let kick = FinishingMove(slot: 0, action: .kick)
    #expect(select() == FinishingMove(slot: 1, action: .kick))
    first.hit(damageQ12: 80 * 4096, heading: 0)
    #expect(select() == kick)
    #expect(select(hold: true) == FinishingMove(slot: 0, action: .stomp))
    #expect(select(gait: true) == nil)
    #expect(select(gun: true) == nil)
    second.hit(damageQ12: 85 * 4096, heading: 0)
    for distance in 3480...3482 {
        #expect(select(distance) == (distance <= 3481 ? kick : nil))
    }
    for sign in [-1, 1] {
        for height in 1227...1229 {
            #expect(select(height: sign * height) == (height < 1228 ? kick : nil))
        }
    }
    for angle in [-1024, -1023, -1022, 1278, 1279, 1280] {
        #expect(select(angle: angle) == (angle == -1024 || angle == 1280 ? nil : kick))
    }

    // The local gait blend supplies the lockout signal to Combat Test.
    var f = RangeFixture(distance: 0.6, health: 165)
    f.tap(.attack)
    f.advance(270)
    f.player.stage(.walk, seconds: 0, collision: arena)
    f.player.stage(.run, seconds: 0.05, collision: arena)
    #expect(f.player.changingGait)
    f.tap(.attack)
    f.scene.tick(f.time.next(), player: &f.player, controls: [.forward], running: true, collision: arena)
    #expect(f.scene.fullBody == nil && f.scene.phase == .lowered)
    f.player.stage(.run, seconds: 0.05, collision: arena)
    #expect(!f.player.changingGait)
    f.advance(1)
    #expect(f.scene.fullBody == nil && f.scene.phase == .lowered)
    f.tap(.attack)
    f.advance(6)  // 278, before the release poll
    #expect(f.scene.fullBody == nil)
    f.advance(1)
    #expect(f.scene.fullBody?.frame == 457)
}

// ae9ba34 EUR Utils 230–249, Player 3653–3719. With the reference
// at +135°, -135° is +90° away across the seam. Mirror for left.
// Exercise both signs separately from SHR's animation clock.
@Test func combatSwitchGate() {
    let rules = AimRules()
    let arena = RangeFixture(distance: 4).collision
    for sign in [-1, 1] {
        let x = Float(sign)
        let actors = [aimBody([x, 0, 1]), aimBody([-x, 0, 1]), aimBody([x, 0, 0])]
        let trace = CombatTrace(bodies: actors, collision: arena)
        let start = x * .pi * 0.75
        let side = trace.lock(
            from: .zero, yaw: start, previous: 0,
            search: rules.change(sign), reference: start)
        #expect(side == AimLock(index: 1, pitch: 1024))
        let reverse = trace.lock(
            from: .zero, yaw: start, previous: 0,
            search: rules.change(-sign), reference: start)
        #expect(reverse == AimLock(index: 2, pitch: 1024))

        // Regression on the local 120 Hz clock. A held direction is
        // sampled again once Unk29 ends, even without a new key edge.
        var f = RangeFixture(distance: 5, second: [-5.5 - x * 5, -151])
        f.scene.aimRules.extraAutoAiming = false
        let controls: Set<Control> = [sign > 0 ? .right : .left]
        f.scene.key(.aim, down: true)
        f.advance(80)
        f.advance(1, controls: controls)
        #expect(f.scene.target == 1 && f.scene.phase == .switching)
        var shot = f
        shot.tap(.attack)
        // The alternate body turn ends at poll 9. Poll 10 blends
        // to key 594. From t=81 poll 11 is global poll 27 at t=130.
        shot.advance(48)
        #expect(shot.scene.status.rounds == 15 && shot.scene.upper.frame == 594)
        #expect(abs((shot.player.yaw + x * .pi / 2).wrapped) < 0.001)
        shot.advance(1)
        #expect(shot.scene.status.rounds == 14 && shot.scene.phase == .firing)
        f.advance(43, controls: controls)
        #expect(f.scene.target == 1)
        f.advance(1, controls: controls)
        #expect(f.scene.target == nil)
    }
}

// ae9ba34 EUR. Isolated player_control.c 3913–4077, 2520,
// Math_ShortestAngleGet and chara/anim.c Anim_BlendLinear / Anim_PlayOnce.
// Fixed ratan2 stub, unlocked arms, no locomotion, key 592 at update 0.
// Rows 80–83 and 116–119. Unk9 set. After entering Attack, blend to
// 594, then test hitStartKeyframe == 0 before advancing animation.
// Each row is the result AFTER one supplied Q12 delta, not a render frame.
@Test func combatSwitchTiming() {
    func replay(
        _ target: Int, extra: Bool, start: Int = 2048, weapon: Weapon = .handgun,
        delta: Int = 164, fire: Int, expectedBody: [Int] = [], expectedAim: [Int] = []
    ) {
        var state = AimSwitch(body: start, aim: start, weapon: weapon, throughAttack: true)
        state.step(target: target, extra: extra, delta: 0)
        #expect(state.stage == .turning && state.key == 592 && state.body == start)
        let keys =
            weapon == .handgun
            ? [582, 583, 585, 586, 588, 590, 591, 592] : [582, 583, 584, 585, 586, 588, 589, 590, 591, 592]
        for tick in 1...fire {
            state.step(target: target, extra: extra, delta: delta)
            if tick <= expectedBody.count { #expect(state.body == expectedBody[tick - 1]) }
            if tick <= expectedAim.count { #expect(state.aim == expectedAim[tick - 1]) }
            if delta == 164 && tick < fire - 1 { #expect(state.key == keys[min(tick, keys.count) - 1]) }
            if tick < fire - 2 { #expect(state.stage == .turning) }
            if tick == fire - 2 { #expect(state.stage == .attack) }
            if tick == fire - 1 { #expect(state.stage == .attack && state.key == 594) }
            if tick == fire { #expect(state.stage == .fire) }
        }
    }

    replay(
        3072, extra: true, fire: 14, expectedBody: Array(repeating: 2048, count: 12),
        expectedAim: [2201, 2354, 2507, 2660, 2813, 2966, 2432, 2585, 2738, 2891, 3044, 2432])
    replay(
        1024, extra: true, fire: 14, expectedBody: Array(repeating: 2048, count: 12),
        expectedAim: [1894, 1740, 1586, 1432, 1278, 1124, 1664, 1510, 1356, 1202, 1048, 1664])
    replay(
        3072, extra: false, fire: 11,
        expectedBody: [2201, 2385, 2600, 2846, 3101, 3072, 3072, 3072, 3072],
        expectedAim: [2048, 2201, 2385, 2600, 2846, 3072])
    replay(1024, extra: false, fire: 11, expectedBody: [1894, 1709, 1493, 1247, 991, 1024])
    replay(2560, extra: true, start: 1536, fire: 14, expectedAim: [1689, 1842, 1995, 2148])
    replay(
        512, extra: false, start: 3584, weapon: .shotgun, fire: 13,
        expectedBody: [3737, 3921, 40, 286, 541, 512])
    replay(
        512, extra: true, start: 3584, weapon: .shotgun, fire: 14,
        expectedAim: [3737, 3890, 4043, 100, 253, 406, 3968])
    replay(1024, extra: true, delta: 82, fire: 23)
    replay(1024, extra: false, delta: 82, fire: 17)
    // 128 units is inclusive only in the PAL default branch.
    replay(128, extra: true, start: 0, fire: 3, expectedAim: [128])
    replay(128, extra: false, start: 0, fire: 11, expectedBody: [153, 128])

    // Player 3929. Losing the slot cancels a pending attack before
    // steering, even if the same bearing becomes available next tick.
    for extra in [false, true] {
        var lost = AimSwitch(body: 2048, aim: 2048, weapon: .handgun, throughAttack: true)
        lost.step(target: 3072, extra: extra, delta: 164)
        #expect(lost.stage == .turning)
        lost.step(target: nil, extra: extra, delta: 164)
        #expect(lost.stage == .lost && lost.body == (extra ? 2048 : 2201))
        for _ in 0..<18 { lost.step(target: 3072, extra: extra, delta: 164) }
        #expect(lost.stage == .lost)
    }
}

// ae9ba34 EUR Player_CombatUpdate 7790–7856, 8036–8055,
// Combat_AttackPerform 159–162 and Combat_AttackUpdate 579–591.
// Inject consecutive Q8 hand and target samples at raise, follow-up
// and turn. The target moves between shots. Reset the spread stream
// for each isolated shot. The middle sample has an intervening actor.
// Isolated C pellet math with rounded Q12 sine and draws 1918,2814
// gives the first shotgun vectors (43,489,-4067), (4067,489,44),
// (-28,3221,2530) in SHR axes. The isolated ray helpers in combatRayContacts
// supply the exact Q8 contacts on a 0.25 m cylinder.
@Test func combatGunRay() throws {
    let arena = RangeFixture(distance: 2).collision
    let hands: [SIMD3<Float>] = [[0, 1, 0], [0.125, 1, 0], [0.125, 1, 0.125], [0, 1, 0.125]]
    let centers: [SIMD3<Float>] = [[0.125, 1, -1.5], [1.625, 1, 0.125], [0, 2.5, 1.625]]
    let pistol: [SIMD3<Float>] = [[0, 256, -328], [192, 256, 0], [32, 585, 361]]
    let shotgun: [SIMD3<Float>] = [[3, 296, -326], [192, 276, 2], [28, 672, 359]]
    for i in centers.indices {
        let target = BodyVolume(center: centers[i], bottom: 0, top: 4, radius: 0.25)
        let other = BodyVolume(center: [1, 1, 0], bottom: 0, top: 4, radius: 0.25)
        let trace = CombatTrace(bodies: [target, i == 1 ? other : nil], collision: arena)
        let facing = Float(i) * .pi / 2
        let rules = AimRules()
        for weapon in [Weapon.handgun, .shotgun] {
            let lock = try #require(
                trace.lock(
                    from: hands[i], yaw: facing, previous: 0,
                    search: rules.attack(weapon)))
            let hand = GunRay.joint(hands[i + 1] + SIMD3(repeating: 0.001))
            let ray = trace.gunRay(from: hands[i], hand: hand, yaw: facing, lock: lock, rules: rules)
            #expect(ray.origin == hands[i] && hand == hands[i + 1])
            #expect(ray.yaw == i * 1024)
            #expect(ray.pitch == (i == 2 ? 1536 : 1024))
            var random = CombatRandom()
            let hits = random.fire(
                weapon: weapon, ray: ray, aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 6144]), trace: trace)
            let first = try #require(hits.first)
            #expect(first.index == (i == 1 ? 1 : 0))
            let expected = weapon == .handgun ? pistol[i] : shotgun[i]
            #expect(first.point * 256 == expected)
        }
    }
    // Integration guard against using either hand for both quantities.
    // The blend key 594 shifts the ray origin by 1 m. The active hand
    // returns to centre. Even the outer shotgun pellets miss this cylinder.
    for weapon in [Weapon.handgun, .shotgun] {
        var f = RangeFixture(distance: 1.5, lateralRecoil: 1)
        f.tap(.select(weapon))
        f.tap(.attack)
        f.advance(50)
        #expect(f.scene.upper.frame == 594 && f.scene.status.rounds == weapon.capacity)
        f.advance(1)
        #expect(f.scene.status.rounds == weapon.capacity - 1)
        #expect(f.scene.dogs[0].hp == 210 && f.scene.impact == nil)
    }

    // A fallen target at 3 m scales 119 by (9 - 0.5)/16 before halving.
    #expect(
        GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 12288], fallen: true)) == 32)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 8192]), dark: true) == 144)
}

@Test func combatPronePriority() {
    let center = BodyVolume(center: [0, 0.2, -4], bottom: 0, top: 0.3, radius: 0.14)
    let side = BodyVolume(center: [1, 0.6, -4], bottom: 0.2, top: 0.8, radius: 0.14)
    let trace = CombatTrace(bodies: [center, side], collision: RangeFixture(distance: 4).collision, flagged: [0])
    #expect(trace.lock(from: [0, 1, 0], yaw: 0, previous: nil, search: AimRules().raise)?.index == 1)
    #expect(trace.lock(from: [0, 1, 0], yaw: 0, previous: 0, search: AimRules().raise)?.index == 0)
}

// ae9ba34 EUR, Player_UpperBodyMainUpdate 3252, 3654 and its nested
// Player_CombatAnimUpdate 2798/3193, before Player_CombatUpdate. Isolated
// with an aligned target, bank 4, delta 162, aim from update 1, fire held
// from 36. Stub the slot search, clear the outgoing request after each tick.
// Match the actual request key and the Q12 seconds returned by func_8007FD2C.
@Test func combatAimClock() {
    var f = RangeFixture(distance: 6, health: 500)
    f.scene.key(.aim, down: true)
    let checkpoints = [
        12: 0, 13: 0, 14: 162, 25: 1944, 35: 3564, 36: 3726, 37: 3888,
        38: 4050, 39: 4212, 47: 5508, 48: 5670, 49: 0, 50: 162, 51: 324, 52: 486,
    ]
    for tick in 1...52 {
        if tick == 36 { f.scene.key(.attack, down: true) }
        if tick == 38 {
            f.scene.tick(CombatStep(vCount: 0), player: &f.player, controls: [], running: false, collision: f.collision)
            #expect(f.scene.aimTime == 3888 && f.scene.status.rounds == 15)
        }
        f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: [], running: false, collision: f.collision)
        if let value = checkpoints[tick] {
            #expect(f.scene.aimTime == value, "update \(tick)")
            #expect(f.scene.status.rounds == (tick < 38 ? 15 : tick < 52 ? 14 : 13))
        }
    }
    var free = RangeFixture(distance: 15)
    free.scene.key(.aim, down: true)
    free.advance(100)
    free.tap(.attack)
    free.advance(65)
    #expect(free.scene.aimTime == 0 && free.scene.target == nil)
}

// Isolated Combat_AttackUpdate 459-554 on the same EUR revision. Use the
// unjittered radius before Rng_RandQ12, with SquareRoot12 represented by
// even-exponent normalization and truncated sqrt(m * 262144) for m in 64...255.
// Range uses all three positions. Each square truncates independently.
@Test func combatSpreadThresholds() {
    for (time, radius) in [
        (0, 119), (2048, 119), (2049, 119), (2082, 118), (2268, 115),
        (2430, 112), (2754, 107), (3402, 96), (4050, 85), (4374, 80),
        (5103, 68), (6163, 50), (8191, 17), (8192, 17), (9000, 17),
    ] {
        #expect(GunAttack.handgun.spreadRadius(aimTime: time, target: nil) == radius)
    }
    for (x, expected) in [(8255, 0), (8256, 60), (8257, 60), (16511, 60), (16512, 119), (16513, 119)] {
        #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [x, 0, 0])) == expected)
    }
    let cases: [(SIMD3<Int>, [Int])] = [
        ([11675, 11577, 1017], [60, 144, 58, 141]), ([8192, 1023, 64], [60, 144, 13, 32]),
        ([8192, 1023, 0], [0, 144, 0, 32]), ([8192, 1024, 0], [60, 144, 13, 32]),
        ([16384, 2047, 0], [60, 144, 59, 141]), ([16384, 2048, 0], [119, 144, 117, 141]),
        ([1295, 2590, 11], [0, 144, 0, 0]), ([2887, 2311, 1111], [0, 144, 0, 3]),
    ]
    for (offset, expected) in cases {
        for (i, radius) in expected.enumerated() {
            let victim = ShotTarget(from: .zero, to: SIMD3<Float>(offset) / 4096, fallen: i >= 2)
            #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: victim, dark: i & 1 != 0) == radius)
        }
    }
}

// ae9ba34 EUR, Player_UpperBodyMainUpdate 3862–4077, outer update 2520,
// func_8007D090, delta 162. Run the initial raise with search fixed on
// slot zero, ratan2 rounded to 4096 units/turn. Update 1 only arms the
// lock. On bank 52 the target moves on updates 11 and 15, after the
// second change only the upper body should follow.
@Test func combatRaiseSteering() {
    var right = AimSteering(body: 0, aim: 0)
    var left = AimSteering(body: 0, aim: 0)
    let headings = [0, 3944, 3761, 3677, 3677, 3677, 3677, 3677, 3677, 3677, 3932, 3936, 3936]
    for tick in 2...13 {
        let target = tick < 11 ? 3677 : 3936
        left.step(from: left.body, to: target, extra: false, atEnd: tick == 13, delta: 162)
        #expect(left.body == headings[tick - 1])
        let prior = headings[tick - 2]
        #expect(left.aim == (left.aligned ? target : prior))
        right.step(from: right.body, to: 512, extra: true, atEnd: tick == 13, delta: 162)
        #expect(right.body == 0)
        #expect(right.aim == (tick < 5 ? (tick - 1) * 151 : 384))
        #expect(right.aligned == (tick >= 5))
    }
    for (delta, body) in [(-129, 3944), (-128, 3944), (-127, 3969), (127, 127), (128, 151), (129, 151)] {
        #expect(AimSteering.pipe(body: 0, target: delta, delta: 162) == body)
        var s = AimSteering(body: 0, aim: 0)
        s.step(from: 0, to: delta, extra: true, atEnd: false, delta: 162)
        #expect(s.aligned == (abs(delta) <= 128))
        s.step(from: s.body, to: 2048, extra: false, atEnd: true, delta: 162)
        #expect(s.aligned && s.body == 2048 && s.aim == 2048)
    }
}

// Same isolated player update, with a fixed unblocked target (−1, 0, 2)
// in game coordinates. A one-poll press at update 12 yields tap on 13.
// Verify search -> turn -> hit interval independently of the rig or AI.
@Test func combatPipeSteering() {
    for extra in [true, false] {
        let collision = RangeFixture(distance: 6).collision
        let rig = CombatRig(
            body: { _ in
                BodyVolume(center: [-1, 0.6, -2], bottom: 0.3, top: 0.8, radius: 0.25)
            },
            foot: { _, _ in
                MeleeLine(hand: .zero, direction: [0, 0, -1])
            },
            grip: { _, _, _, _, _, _ in
                ([0, 0.8, 0], [0, 0.6, -0.75])
            })
        var scene = CombatScene(collision: collision, rig: rig, spawns: [[0, -30]])
        var player = TownPlayer(collision: collision)
        player.place(at: .zero, facing: 0, collision: collision)
        scene.aimRules.extraAutoAiming = extra
        scene.key(.select(.pipe), down: true)
        scene.key(.aim, down: true)
        for tick in 1...25 {
            scene.key(.attack, down: tick == 12)
            scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: collision)
            let expected = extra || tick < 14 ? 0 : tick == 14 ? 3944 : tick == 15 ? 3792 : 3794
            #expect(GroanerMovement.units(player.yaw) & 4095 == expected, "update \(tick)")
            if tick == 12 { #expect(scene.target == nil) }
            if tick == 13 { #expect(scene.target == 0 && scene.phase == .swing) }
            if tick == 25 { #expect(scene.upper.frame == 645) }
        }
    }
}

// Replay the shotgun case in combatRaiseSteering through the whole scene.
// Translate the player relative to a fixed target for the two bearing changes.
// Stub the hand on the centreline so the mode 4/0 probes remain unobstructed.
@Test func combatMovingRaise() {
    let collision = RangeFixture(distance: 6).collision
    let rig = CombatRig(
        body: { _ in
            BodyVolume(center: [-3, 0.6, -4], bottom: 0.3, top: 0.8, radius: 0.25)
        },
        foot: { player, _ in
            MeleeLine(hand: player.position + [0, 0.2, 0], direction: [0, 0, -1])
        },
        grip: { player, _, _, _, _, _ in
            (player.position + [0, 0.8, 0], player.position + [0, 0.6, -0.75])
        })
    var scene = CombatScene(collision: collision, rig: rig, spawns: [[0, -30]])
    var player = TownPlayer(collision: collision)
    player.place(at: .zero, facing: 0, collision: collision)
    scene.aimRules.extraAutoAiming = false
    scene.key(.select(.shotgun), down: true)
    scene.key(.aim, down: true)
    for tick in 1...16 {
        if tick == 11 || tick == 15 {
            player.place(at: [tick == 11 ? -2 : -1, 0], facing: player.yaw, collision: collision)
        }
        scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: collision)
        let headings = [0, 3944, 3761, 3677, 3677, 3677, 3677, 3677, 3677, 3677, 3932, 3936, 3936, 3936, 3936, 3936]
        #expect(GroanerMovement.units(player.yaw) & 4095 == headings[tick - 1], "update \(tick)")
        #expect(scene.target == 0 && scene.phase == (tick < 13 ? .raising : .aiming))
        #expect(scene.flex.yaw == (tick == 11 ? -255 : tick >= 15 ? -142 : 0), "update \(tick)")
    }
}
