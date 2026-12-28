import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test(.needsDisc)
func combatBanks() throws {
    let disc = try TestDisc.library()
    let assets = try TestDisc.combatAssets()
    let hero = assets.hero
    #expect(assets.cues.count == CombatCue.allCases.count)
    #expect(assets.cues.values.allSatisfy { $0.sample.blockCount > 0 })
    #expect(assets.deathPositions(PoseSample(frame: 678)) != assets.deathPositions(PoseSample(frame: 713)))
    let reactions = [718, 737, 758, 777].map { assets.deathPositions(PoseSample(frame: $0)) }
    #expect(Set(reactions).count == 4)
    // A real right-foot sweep must reach a prone body. Use the same
    // standing ground offset and axis convention as the game.
    let f = RangeFixture(distance: 1)
    let rig = CombatRig(assets)
    let body = BodyVolume(center: f.player.position + [0, 0.2, 0.5], bottom: 0, top: 0.3, radius: 0.14)
    for window in [470...477, 493...498] {
        let attack: MeleeSweep.Attack = window.lowerBound == 470 ? .kick : .stomp
        var sweep = MeleeSweep()
        let hit = window.contains { key in
            let foot = rig.foot(f.player, PoseSample(frame: key))
            return sweep.finish(
                attack, offset: key - (attack == .kick ? 457 : 485), player: f.player.position,
                line: foot, trace: CombatTrace(bodies: [body], collision: f.collision)) != nil
        }
        #expect(hit)
    }
    let shape = assets.dogCollision.shape(PoseSample(frame: 363))
    #expect(shape.top == 3031.0 / 4096 && shape.radius == 573.0 / 4096)
    #expect(shape.offset == SIMD2<Float>(81, 491) / 4096)
    let mid = assets.dogCollision.shape(PoseSample(frame: 363, next: 364, fraction: 0.5))
    #expect(mid.offset.x == 60.0 / 4096)
    #expect(assets.dogCollision.shape(PoseSample(frame: 214)).top == 3194.0 / 4096)
    for (key, x) in [(371, -40), (379, -81), (380, -40), (383, 0), (392, 81), (393, 40), (396, -40)] {
        let walking = assets.dogCollision.shape(PoseSample(frame: key))
        #expect(walking.offset.x == Float(x) / 4096)
        #expect(walking.outerRadius == 901.0 / 4096)
    }
    for weapon in Weapon.allCases {
        let arm = assets[weapon]
        func sample(_ frame: Int) -> [SIMD3<Float>] {
            arm.vertices(
                hero: hero, locomotion: PoseSample(frame: 503), from: nil, blend: 1,
                upper: PoseSample(frame: frame), weight: 1, pitch: 0
            ).item
        }
        let moving = arm.vertices(
            hero: hero, locomotion: PoseSample(frame: 26), from: nil, blend: 1,
            upper: nil, weight: 1, pitch: 0, running: true)
        let base = hero.positions(frame: 26)
        // The extra hand submeshes are at the end of the ILM sequence.
        #expect(moving.hero.prefix(60) == base.prefix(60))
        #expect(moving.hero != base)
        if weapon == .blaster {
            #expect(arm.impact == nil && arm.empty == nil && arm.reload == nil)
            #expect(arm.model.name == "HPRGUN" && arm.model.texturePath == "ITEM/HPRGUN.TIM")
            #expect(sample(568) != sample(574) && !sample(579).isEmpty)
            continue
        }
        let impact = try #require(arm.impact)
        #expect(impact.sample != arm.attack.sample)
        let ready = sample(579)
        #expect(!ready.isEmpty && ready.count == arm.model.uvs.count)
        #expect(ready != sample(600))
        #expect((arm.reload != nil) == !weapon.isMelee)
        if weapon.isMelee {
            #expect(arm.empty == nil)
        } else {
            // g_Player_EquippedWeaponInfos 6/7/8 → 1285/1292/1289, EUR
            // g_Vab_InfoTable 5/12/9 → weapon program 0, tone 2, note 50.
            let name = weapon == .handgun ? "PISTOL" : (weapon == .rifle ? "RIFEL" : "SHOTGUN")
            let dry = try SoundBank(disc.file("SND/\(name).VAB")).effect(program: 0, note: 50)
            #expect(arm.empty?.sample == dry.sample)
            #expect(arm.empty?.sample != arm.attack.sample && arm.empty?.sample != arm.reload?.sample)
        }
    }
}

// ae9ba34 EUR, Player_LowerBodyUpdate, Player_UpperBodyMainUpdate,
// Player_CombatStateUpdate and Anim_BlendLinear / Anim_PlayOnce. Isolated
// with an aligned target, an attack buffered through the raise and Q12
// increments of floor(t * 4096 / 120). See combatWeaponPose for both masks.
@Test func combatHandgunContactAndReload() {
    var f = RangeFixture(distance: 2)
    f.tap(.attack)
    f.advance(47)
    #expect(f.scene.upper.frame == 592)
    #expect(f.scene.status.rounds == 15)
    f.advance(1)
    #expect(f.scene.phase == .priming)
    // Player_CombatAnimUpdate reads the key before Anim_BlendLinear.
    // Link at 49, active key 594 at 50, hit test at 51.
    f.advance(2)
    #expect(f.scene.upper.frame == 594 && f.scene.status.rounds == 15)
    f.advance(1)
    #expect(f.scene.upper.frame == 594 && f.scene.upper.fraction == 850.0 / 4096)
    // At draw 262 the same schedule as combatRandomOrder (2 m case)
    // has consumed 242 earlier draws, both pitches, 14 muzzle samples,
    // the spread multiplier, radius and angle.
    #expect(f.scene.status.rounds == 14)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - 449200)
    f.advance(1)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - 449200)
    #expect(f.scene.sound == nil)
    f.tap(.reload)
    f.advance(50)  // 604 at 98, recovery at 99, R at 100, active at 102
    #expect(f.scene.upper.frame == 605)
    // Player 4131–4171 reads 605+37 before advancing, then 658.
    f.advance(148)
    #expect(f.scene.upper.frame == 642 && f.scene.sound == nil)
    f.advance(1)
    if case .reload(.handgun) = f.scene.sound {} else { Issue.record("Missing reload sound") }
    f.advance(64)
    #expect(f.scene.upper.frame == 658 && f.scene.status.rounds == 14)
    f.advance(1)
    #expect(f.scene.status.rounds == 15)
    #expect(!f.scene.status.reloading)
}

// ae9ba34 EUR Items_AmmoReloadCompute (item_screens_3.c 3765–3787).
// Isolated C routine, actual capacities 15 and 6 indexed as slots 0 and
// 1. Loaded 0 / capacity-2 / capacity × reserve 0 / 1 / capacity.
@Test func combatAmmunition() {
    typealias Count = CombatAmmunition.Count
    for weapon in [Weapon.handgun, .shotgun] {
        let n = weapon == .handgun ? 15 : 6
        let expected =
            weapon == .handgun
            ? [[0, 0], [1, 0], [15, 0], [13, 0], [14, 0], [15, 13], [15, 0], [15, 1], [15, 15]]
            : [[0, 0], [1, 0], [6, 0], [4, 0], [5, 0], [6, 4], [6, 0], [6, 1], [6, 6]]
        var result = [[Int]]()
        for loaded in [0, n - 2, n] {
            for reserve in [0, 1, n] {
                var store = CombatAmmunition(
                    unlimited: false, inventory: [weapon: Count(loaded: loaded, reserve: reserve)])
                let other: Weapon = weapon == .handgun ? .shotgun : .handgun
                let untouched = store[other]
                store.refill(weapon)
                let end = store[weapon]
                result.append([end.loaded, end.reserve])
                #expect(!store.canReload(weapon))
                store.refill(weapon)
                #expect(store[weapon] == end && store[other] == untouched)
            }
        }
        #expect(result == expected)
    }
}

// Player 4131–4183, 4269–4295 and 4510–4524. The manual R shortcut
// enters the same animation as an empty magazine under sustained aim.
// No inventory writes at the sound key, only at the terminal key.
@Test func combatMagazineTransfer() {
    for weapon in [Weapon.handgun, .shotgun] {
        let handgun = weapon == .handgun
        let n = handgun ? 15 : 6
        for reserve in [0, 1, n] {
            var f = RangeFixture(distance: 25)
            f.scene.ammunition = CombatAmmunition(
                unlimited: false,
                inventory: [
                    weapon: .init(loaded: n - 2, reserve: reserve)
                ])
            f.tap(.select(weapon))
            f.advance(1)
            var aim = f
            aim.scene.key(.aim, down: true)
            aim.advance(1)
            #expect(aim.scene.phase == .raising && aim.scene.sound == nil)
            #expect(aim.scene.status.rounds == n - 2 + min(reserve, 2))
            #expect(aim.scene.status.reserve == max(0, reserve - 2))

            f.tap(.reload)
            f.advance(1)
            if reserve == 0 {
                #expect(f.scene.phase == .lowered && f.scene.sound == nil)
            } else {
                #expect(f.scene.phase == .reload && f.scene.upper.frame == 503)
                f.advance(1)
                #expect(f.scene.upper.next == 605 && f.scene.upper.fraction == 3400.0 / 4096)
                f.advance(1)
                #expect(f.scene.upper.frame == 605)
                // Host samples at 120 Hz, rows 85/121 advance 30/17 keys/s.
                // Start at t=4. Use the Q12 difference between cumulative clocks.
                let cue = handgun ? 148 : 163
                let last = handgun ? 213 : 255
                f.advance(cue)
                #expect(f.scene.upper.frame == (handgun ? 642 : 628) && f.scene.sound == nil)
                f.advance(1)
                #expect(f.scene.sound == .reload(weapon) && f.scene.noise == 32)
                #expect(f.scene.status.rounds == n - 2 && f.scene.status.reserve == reserve)
                f.advance(1)
                #expect(f.scene.sound == nil)
                f.advance(last - cue - 2)
                #expect(f.scene.upper.frame == (handgun ? 658 : 641))
                #expect(f.scene.status.rounds == n - 2 && f.scene.status.reserve == reserve)
                f.advance(1)
                #expect(!f.scene.status.reloading && f.scene.sound == nil)
            }
            #expect(f.scene.status.rounds == n - 2 + min(reserve, 2))
            #expect(f.scene.status.reserve == max(0, reserve - 2))
            f.tap(.select(.pipe))
            f.advance(1)
            #expect(f.scene.weapon == .pipe && f.scene.status.reserve == nil)
            f.tap(.select(weapon))
            f.advance(1)
            #expect(f.scene.status.rounds == n - 2 + min(reserve, 2))
            #expect(f.scene.status.reserve == max(0, reserve - 2))
        }

        // Emptied while aiming. A new action with stock selects reload.
        var f = RangeFixture(distance: 25)
        f.tap(.select(weapon))
        f.scene.key(.aim, down: true)
        f.advance(80)
        f.scene.ammunition = CombatAmmunition(
            unlimited: false,
            inventory: [
                weapon: .init(loaded: 0, reserve: 1)
            ])
        f.tap(.attack)
        f.advance(1)
        #expect(f.scene.phase == .reload && f.scene.status.rounds == 0)
        f.advance(handgun ? 216 : 258)
        #expect(f.scene.status.reserve == 0 && f.scene.status.rounds == 1)
        f.advance(60)
        #expect(f.scene.phase == .aiming && f.scene.status.rounds == 1)
        #expect(f.scene.sound == nil && f.scene.effects.flash == nil)
    }
}

// Player_CombatAnimUpdate 3066–3105. Both empty firearms produce a
// click, 32 noise and a jump from 594 to 604-3 before the active step.
// At native t=51, delta 34, both still show key 601 after the jump.
@Test func combatDryTrigger() {
    for weapon in [Weapon.handgun, .shotgun] {
        var f = RangeFixture(distance: 2)
        f.scene.ammunition = CombatAmmunition(
            unlimited: false,
            inventory: [
                weapon: .init(loaded: 0, reserve: 0)
            ])
        f.tap(.select(weapon))
        f.tap(.attack)
        f.advance(50)
        #expect(f.scene.upper.frame == 594 && f.scene.sound == nil)
        f.advance(1)
        #expect(f.scene.sound == .empty(weapon) && f.scene.noise == 32)
        #expect(f.scene.upper.frame == 601 && f.scene.upper.fraction == Float(weapon == .handgun ? 850 : 748) / 4096)
        #expect(f.scene.effects.flash == nil && f.scene.impact == nil)
        #expect(f.scene.status.rounds == 0 && f.scene.status.reserve == 0)
        #expect(f.scene.dogs.map { $0.hp } == [210, 210])
        f.advance(1)
        #expect(f.scene.sound == nil && f.scene.status.rounds == 0)
    }
}

/// Harry keeps an empty weapon in his hand, and every pull of the trigger clicks.
@Test(arguments: [Weapon.handgun, .shotgun]) func combatEmptyWeaponStaysInHand(_ weapon: Weapon) {
    var f = RangeFixture(distance: 2)
    f.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [weapon: .init(loaded: 1, reserve: 0)])
    f.tap(.select(weapon))

    var sounds = [CombatSound.Sample]()
    for _ in 0..<4 {
        f.tap(.attack)
        for _ in 0..<240 {
            f.advance(1)
            if let sound = f.scene.sound { sounds.append(sound) }
        }
        #expect(f.scene.isArmed && f.scene.weapon == weapon)
    }
    #expect(sounds == [.attack(weapon)] + Array(repeating: .empty(weapon), count: 3), "\(sounds)")
}

@Test func combatOcclusionRangeAndStop() {
    for (distance, wall) in [(Float(6), true), (13, false)] {
        var f = RangeFixture(distance: distance, blocked: wall)
        f.tap(.attack)
        f.advance(35)
        if wall {
            f.advance(60)
            #expect(f.scene.upper.frame == 594 && f.scene.status.rounds == 15)
            f.advance(1)
            #expect(f.scene.target == nil && f.scene.phase == .firing)
        } else {
            // At 13 m the raise cone misses but the 7+7 m attack search
            // succeeds. The switch starts from 579, then reaches 582 at
            // poll 8 and 592 at poll 15. Attack link on polls 16 and 17.
            #expect(f.scene.target == 0 && f.scene.phase == .switching)
            #expect(f.scene.upper.frame == 579 && f.scene.status.rounds == 15)
            f.advance(4)
            #expect(f.scene.upper.frame == 582 && f.scene.sound == nil)
            f.advance(47)
            #expect(f.scene.upper.frame == 594 && f.scene.status.rounds == 15)
            f.advance(1)
            #expect(f.scene.phase == .firing && f.scene.upper.frame == 595)
        }
        #expect(f.scene.status.rounds == 14)
        #expect(f.scene.dogs.allSatisfy { $0.hp == 210 })
    }
    var f = RangeFixture(distance: 6)
    f.scene.key(.attack, down: true)
    f.advance(10)
    f.scene.stop()
    f.advance(200)
    #expect(f.scene.status.rounds == 15)
    #expect(f.scene.phase == .lowered)
}

// ae9ba34 EUR Player_Controller 8631–8654. C fragment with PAL Cross
// (0x4000) and zeroed globals. Each triple is the state *after* a poll,
// in hold / attack / shoot order. A set tap bit clears the five-bit word
// even on the next press. The aimed firearm path skips all three shifts.
@Test func combatWeaponInputInterruption() {
    var input = WeaponInput()
    let ammo = CombatAmmunition(unlimited: false, inventory: [.handgun: .init(loaded: 1, reserve: 2)])
    func press(_ key: CombatKey) {
        input.set(key, down: true, phase: .aiming, reacting: false, finishing: false)
    }
    press(.aim)
    press(.select(.shotgun))
    press(.reload)
    press(.attack)
    input.set(.attack, down: false, phase: .aiming, reacting: false, finishing: false)
    #expect(input.trigger.requested && input.selection == .shotgun)
    input.interrupt()
    #expect(input.aim && !input.trigger.requested && input.selection == nil)
    #expect(input.nextPhase(.lowered, weapon: .handgun, track: nil, ammunition: ammo) == .raising)

    // Reselecting the same gun keeps its pending reload. Switching guns cancels it.
    press(.reload)
    press(.select(.handgun))
    #expect(input.takeSelection(replacing: .handgun) == nil)
    #expect(input.nextPhase(.aiming, weapon: .handgun, track: nil, ammunition: ammo) == .reload)
    #expect(input.nextPhase(.aiming, weapon: .handgun, track: nil, ammunition: ammo) == nil)
    press(.reload)
    press(.select(.shotgun))
    #expect(input.takeSelection(replacing: .handgun) == .shotgun)
    #expect(input.nextPhase(.aiming, weapon: .handgun, track: nil, ammunition: ammo) == nil)
}

@Test func combatActionPolls() {
    func replay(_ pattern: String) -> [SIMD3<Int>] {
        var input = AttackHistory()
        return pattern.map { key in
            _ = input.poll(down: key == "1", aimedGun: false)
            return [input.held, input.attacking, input.shooting]
        }
    }
    let start: [SIMD3<Int>] = [[1, 0, 0], [3, 0, 0], [7, 0, 0]]
    let decay: [SIMD3<Int>] = [[30, 2, 0], [28, 0, 0], [24, 0, 0], [16, 0, 0], [0, 0, 0]]
    #expect(replay("111000") == start + [[0, 0, 1], [0, 0, 2], [0, 0, 0]])
    #expect(replay("111100000") == start + [[15, 1, 0]] + decay)
    #expect(replay("1111100000") == start + [[15, 1, 0], [31, 3, 0]] + decay)
    #expect(
        replay("1011100100") == [
            [1, 0, 0], [0, 0, 1], [0, 0, 2], [1, 0, 0], [3, 0, 0],
            [0, 0, 1], [0, 0, 2], [1, 0, 0], [0, 0, 1], [0, 0, 2],
        ])
    var input = AttackHistory()
    #expect(input.poll(down: true, aimedGun: false) == nil)
    #expect(input.poll(down: true, aimedGun: true) == .fire)
    #expect(input.held == 1 && input.attacking == 0x4000 && input.shooting == 0x4000)
    #expect(input.poll(down: false, aimedGun: false) == .tap)
    #expect(input.attacking == 0 && input.shooting == 1)
}

// The nominal adapter polls at ceil(n * 120/25). In the ready state
// the fourth true sample selects a heavy attack even if released that
// tick. An off sample instead reads 1110, which selects a light attack.
// Weapon table offsets count from the first active animation key.
@Test func combatAttackChoice() {
    for polls in 3...5 {
        for start in [48, 52] {  // after poll 10 or immediately before poll 11
            var f = RangeFixture(distance: 10)
            f.tap(.select(.pipe))
            f.scene.key(.aim, down: true)
            f.advance(start)
            #expect(f.scene.phase == .aiming)
            f.scene.key(.attack, down: true)
            f.advance(67 - start)  // polls 11, 12 and 13 at 53, 58 and 63
            #expect(f.scene.phase == .aiming)
            if polls == 3 { f.scene.key(.attack, down: false) }
            f.advance(1)
            let light = polls == 3
            #expect(f.scene.phase == (light ? .swing : .heavy))
            #expect(f.scene.upper.frame == 579)
            if polls == 5 { f.advance(4) }  // poll 15 at 72
            f.scene.key(.attack, down: false)
            // The input is consumed at t=68. Link at 69, active at
            // 70. Read 644/596 after 43/58 Q12 increments respectively.
            f.advance((light ? 45 : 60) - (polls == 5 ? 4 : 0))
            #expect(f.scene.upper.frame == (light ? 644 : 596) && f.scene.sound == nil)
            f.advance(1)
            #expect(f.scene.upper.frame == (light ? 644 : 596))
            if case .attack(.pipe) = f.scene.sound {} else { Issue.record("Missing pipe cue") }
            f.advance(1)
            #expect(f.scene.sound == nil)
        }

        // The same poll history while raising must survive until key 579.
        var raising = RangeFixture(distance: 10)
        raising.tap(.select(.pipe))
        raising.scene.key(.attack, down: true)
        let release = polls == 3 ? 19 : (polls == 4 ? 20 : 24)
        raising.advance(release)
        raising.scene.key(.attack, down: false)
        raising.advance(34 - release)
        #expect(raising.scene.phase == (polls == 3 ? .swing : .heavy))
    }
}

@Test func combatPipeWindows() {
    for heavy in [false, true] {
        var f = RangeFixture(distance: 1)
        f.tap(.select(.pipe))
        f.scene.key(.attack, down: true)
        if !heavy { f.scene.key(.attack, down: false) }
        f.advance(36)  // 579 at t=33, accept on 34, two link ticks
        #expect(f.scene.upper.frame == (heavy ? 584 : 637))
        f.advance(heavy ? 58 : 42)
        #expect(f.scene.dogs[0].hp == 210)
        f.advance(1)
        #expect(f.scene.upper.frame == (heavy ? 596 : 644))
        // The stationary synthetic cylinder cannot reach a metre away.
        #expect(f.scene.hp == 100)
        // At 1 m the attack skips the 1.5–3 m decision roll. With
        // both actors active the damage rolls are draws 371 and 441.
        let damage = heavy ? 414450 : 304640
        #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - damage)
        f.advance(30)
        #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - damage)
    }
}

@Test func combatPelletPattern() {
    // At 7 m a 2 m radius and 4 m height cover the whole 170-unit cone.
    let body = BodyVolume(center: [0, 0, -7], bottom: -2, top: 2, radius: 2)
    let trace = CombatTrace(bodies: [body], collision: RangeFixture(distance: 7).collision)
    var random = CombatRandom()
    let ray = GunRay(origin: .zero, yaw: 0, pitch: 1024)
    let hits = random.fire(
        weapon: .shotgun, ray: ray, aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 28672]), trace: trace)
    #expect(hits.count == 12)
    for axis in 0...1 {
        #expect(hits.contains { $0.point[axis] < 0 })
        #expect(hits.contains { $0.point[axis] > 0 })
    }
}

@Test func combatShotgunMagazine() {
    var f = RangeFixture(distance: 2)
    f.tap(.select(.shotgun))
    f.scene.key(.attack, down: true)
    f.advance(85)
    #expect(f.scene.status.rounds == 5)
    // EUR C pellet loop and ray helpers as in combatRayContacts. Seed
    // 1514, yaw 2048, pitch 959, hand Y -205 and cylinder at Z -512
    // in native Q8. Pellets 1, 6, 10 and 11 roll damage. Each hit shifts
    // the random stream for the rest of the 341-unit ring.
    let body = BodyVolume(center: [0, 0.6, 2], bottom: 0.3, top: 0.8, radius: 0.25)
    let trace = CombatTrace(bodies: [body], collision: f.collision)
    var stream = CombatRandom()
    let ray = GunRay(origin: [0, 205.0 / 256, 0], yaw: 2048, pitch: 959)
    let hits = stream.fire(
        weapon: .shotgun, ray: ray, aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, 8192]), trace: trace)
    let rolls = [3864, 4146, 4344, 4498]
    let points: [SIMD3<Float>] = [[-24, 91, 455], [3, 138, 452], [-39, 184, 463], [39, 112, 464]]
    #expect(hits.map { $0.point * 256 } == points)
    #expect(hits.map { $0.damage } == rolls.map { $0 * 50 })
    // The full encounter includes muzzle, audio and blood draws.
    // combatRandomOrder checks the uncapped seven-pellet total.
    #expect(f.scene.dogs[0].healthQ12 == 0)
    #expect(f.scene.dogs[1].hp == 210)
    f.advance(325)
    #expect(f.scene.status.rounds == 0)
    f.advance(55)
    #expect(f.scene.status.reloading)
    f.scene.stop()
    f.advance(262)
    #expect(f.scene.status.rounds == 6)
    f.advance(1)
    #expect(f.scene.status.rounds == 6)
}
