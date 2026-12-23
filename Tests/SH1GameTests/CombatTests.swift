import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private extension CombatScene {
    var dogs: [Groaner] {
        enemies.compactMap { actor in
            if case .groaner(let dog) = actor { return dog }
            return nil
        }
    }

    var bird: AirScreamer? {
        guard case .air(let bird) = enemies.first else { return nil }
        return bird
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatBanks() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let assets = try CombatAssets(disc)
    let hero = assets.hero
    #expect(assets.cues.count == CombatCue.allCases.count)
    #expect(assets.cues.values.allSatisfy { !$0.samples.isEmpty })
    #expect(assets.deathPose(PoseSample(frame: 678)) != assets.deathPose(PoseSample(frame: 713)))
    let reactions = [718,737,758,777].map { assets.deathPose(PoseSample(frame: $0)) }
    #expect(Set(reactions).count == 4)
    // A real right-foot sweep must reach a prone body. Use the same
    // standing ground offset and axis convention as the game.
    let f = RangeFixture(distance: 1)
    let rig = CombatRig(assets)
    let body = BodyVolume(center: f.player.position + [0,0.2,0.5], bottom: 0, top: 0.3, radius: 0.14)
    for window in [470...477, 493...498] {
        let attack: MeleeSweep.Attack = window.lowerBound == 470 ? .kick : .stomp
        var sweep = MeleeSweep()
        let hit = window.contains { key in
            let foot = rig.foot(f.player, PoseSample(frame: key))
            return sweep.finish(attack, offset: key - (attack == .kick ? 457 : 485), player: f.player.position,
                                line: foot, trace: CombatTrace(bodies: [body], collision: f.collision)) != nil
        }
        #expect(hit)
    }
    let shape = assets.dogCollision.shape(PoseSample(frame: 363))
    #expect(shape.top == 3031.0 / 4096 && shape.radius == 573.0 / 4096)
    #expect(shape.offset == SIMD2<Float>(81,491) / 4096)
    let mid = assets.dogCollision.shape(PoseSample(frame: 363, next: 364, fraction: 0.5))
    #expect(mid.offset.x == 60.0 / 4096)
    #expect(assets.dogCollision.shape(PoseSample(frame: 214)).top == 3194.0 / 4096)
    for (key, x) in [(371,-40), (379,-81), (380,-40), (383,0), (392,81), (393,40), (396,-40)] {
        let walking = assets.dogCollision.shape(PoseSample(frame: key))
        #expect(walking.offset.x == Float(x) / 4096)
        #expect(walking.outerRadius == 901.0/4096)
    }
    for weapon in Weapon.allCases {
        let arm = assets[weapon]
        func sample(_ frame: Int) -> [SIMD3<Float>] {
            arm.vertices(hero: hero, locomotion: PoseSample(frame: 503), from: nil, blend: 1,
                         upper: PoseSample(frame: frame), weight: 1, pitch: 0).item
        }
        let moving = arm.vertices(hero: hero, locomotion: PoseSample(frame: 26), from: nil, blend: 1,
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
        #expect(impact.count > 44 && impact != arm.attack)
        let ready = sample(579)
        #expect(!ready.isEmpty && ready.count == arm.model.uvs.count)
        #expect(ready != sample(600))
        #expect(arm.attack.count > 44 && (arm.reload != nil) == !weapon.isMelee)
        if weapon.isMelee {
            #expect(arm.empty == nil)
        } else {
            // g_Player_EquippedWeaponInfos 6/7/8 → 1285/1292/1289, EUR
            // g_Vab_InfoTable 5/12/9 → weapon program 0, tone 2, note 50.
            let name = weapon == .handgun ? "PISTOL" : (weapon == .rifle ? "RIFEL" : "SHOTGUN")
            let dry = try MapSound(bank: disc.file("SND/\(name).VAB"), toneIndex: 2, note: 50)
            #expect(dry.wave.count > 44 && arm.empty == dry.wave)
            #expect(arm.empty != arm.attack && arm.empty != arm.reload)
        }
    }
}

/// Empty floor keeps the actors at known distances while their clocks run.
// Individual views used by the weapon and animation fixtures. The
// runtime keeps all requests in a single ordered per-display buffer.
private extension CombatScene {
    var sound: CombatSound.Sample? {
        sounds.last {
            switch $0.sample {
            case .attack, .reload, .empty: true
            default: false
            }
        }?.sample
    }
    var impact: Weapon? {
        for event in sounds {
            if case .impact(let weapon) = event.sample { return weapon }
        }
        return nil
    }
    var spatial: [(cue: CombatCue, volume: Float, fine: Int)] {
        sounds.compactMap {
            guard case .cue(let cue) = $0.sample else { return nil }
            return (cue, Float($0.gain) / 256, $0.mix.fine)
        }
    }
}

private struct NativeSteps {
    var clock = EventClock(hz: 120)
    var combat = CombatClock()
    mutating func next() -> CombatStep { combat.next(raw: clock.tick()) }
}

private struct RangeFixture {
    var time = NativeSteps()
    let collision: TownCollision
    var player: TownPlayer
    var scene: CombatScene

    init(distance: Float, blocked: Bool = false, health: Int = 210, second: SIMD2<Float> = [-25,-143],
         lateralRecoil: Float = 0, barriers: [StreetBarrier] = [], random: CombatRandom = CombatRandom(),
         street: TownCollision? = nil) {
        let wall = StreetBarrier(start: [-10,-148], end: [-3,-148], radius: 0.1, height: 2)
        collision = street ?? TownCollision(map: MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [],
                                               barriers: blocked ? [wall] : barriers, foliage: nil, location: .opening,
                                               batches: [], instances: 0))
        let rig = Self.rig(lateralRecoil: lateralRecoil)
        scene = CombatScene(collision: collision, rig: rig, spawns: [[-5.5,-146], second],
                            stats: GroanerStats(healthQ12: health * 4096, speedQ12: 4096), random: random)
        player = TownPlayer(collision: collision)
        player.place(at: scene.dogs[0].point - [0, distance], facing: .pi, collision: collision)
    }

    static func rig(lateralRecoil: Float = 0) -> CombatRig {
        CombatRig(body: { dog in
            BodyVolume(center: [dog.position.x,0.6,dog.position.z], bottom: 0.3, top: 0.8, radius: 0.25)
        }, foot: { player, _ in
            MeleeLine(hand: player.position + [0,0.4,0.4], direction: [0,0,1])
        }, grip: { player, _, pose, _, _, _ in
            let offset = pose?.frame == 594 && pose?.fraction == 0 ? lateralRecoil : 0
            let hand = player.position + [offset,0.8,0]
            return (hand, hand + [0,-0.2,0.75])
        })
    }

    mutating func tap(_ key: CombatKey) {
        scene.key(key, down: true)
        scene.key(key, down: false)
    }

    mutating func advance(_ ticks: Int, controls: Set<Control> = []) {
        for _ in 0..<ticks {
            scene.clearSounds()
            scene.tick(time.next(), player: &player, controls: controls, running: false, collision: collision)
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
    #expect(f.scene.upper.frame == 594 && f.scene.upper.fraction == 850.0/4096)
    // At draw 262 the same schedule as combatRandomOrder (2 m case)
    // has consumed 242 earlier draws, both pitches, 14 muzzle samples,
    // the spread multiplier, radius and angle.
    #expect(f.scene.status.rounds == 14)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - 449200)
    f.advance(1)
    #expect(f.scene.dogs[0].healthQ12 == 210 * 4096 - 449200)
    #expect(f.scene.sound == nil)
    f.tap(.reload)
    f.advance(50) // 604 at 98, recovery at 99, R at 100, active at 102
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
        let expected = weapon == .handgun
            ? [[0,0],[1,0],[15,0], [13,0],[14,0],[15,13], [15,0],[15,1],[15,15]]
            : [[0,0],[1,0],[6,0], [4,0],[5,0],[6,4], [6,0],[6,1],[6,6]]
        var result = [[Int]]()
        for loaded in [0,n-2,n] {
            for reserve in [0,1,n] {
                var store = CombatAmmunition(unlimited: false, inventory: [weapon: Count(loaded: loaded, reserve: reserve)])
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
        for reserve in [0,1,n] {
            var f = RangeFixture(distance: 25)
            f.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [
                weapon: .init(loaded: n-2, reserve: reserve)
            ])
            f.tap(.select(weapon))
            f.advance(1)
            var aim = f
            aim.scene.key(.aim, down: true)
            aim.advance(1)
            #expect(aim.scene.phase == .raising && aim.scene.sound == nil)
            #expect(aim.scene.status.rounds == n-2+min(reserve,2))
            #expect(aim.scene.status.reserve == max(0,reserve-2))

            f.tap(.reload)
            f.advance(1)
            if reserve == 0 {
                #expect(f.scene.phase == .lowered && f.scene.sound == nil)
            } else {
                #expect(f.scene.phase == .reload && f.scene.upper.frame == 503)
                f.advance(1)
                #expect(f.scene.upper.next == 605 && f.scene.upper.fraction == 3400.0/4096)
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
                #expect(f.scene.status.rounds == n-2 && f.scene.status.reserve == reserve)
                f.advance(1)
                #expect(f.scene.sound == nil)
                f.advance(last - cue - 2)
                #expect(f.scene.upper.frame == (handgun ? 658 : 641))
                #expect(f.scene.status.rounds == n-2 && f.scene.status.reserve == reserve)
                f.advance(1)
                #expect(!f.scene.status.reloading && f.scene.sound == nil)
            }
            #expect(f.scene.status.rounds == n-2+min(reserve,2))
            #expect(f.scene.status.reserve == max(0,reserve-2))
            f.tap(.select(.pipe))
            f.advance(1)
            #expect(f.scene.weapon == .pipe && f.scene.status.reserve == nil)
            f.tap(.select(weapon))
            f.advance(1)
            #expect(f.scene.status.rounds == n-2+min(reserve,2))
            #expect(f.scene.status.reserve == max(0,reserve-2))
        }

        // Emptied while aiming. A new action with stock selects reload.
        var f = RangeFixture(distance: 25)
        f.tap(.select(weapon))
        f.scene.key(.aim, down: true)
        f.advance(80)
        f.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [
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
        f.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [
            weapon: .init(loaded: 0, reserve: 0)
        ])
        f.tap(.select(weapon))
        f.tap(.attack)
        f.advance(50)
        #expect(f.scene.upper.frame == 594 && f.scene.sound == nil)
        f.advance(1)
        #expect(f.scene.sound == .empty(weapon) && f.scene.noise == 32)
        #expect(f.scene.upper.frame == 601 && f.scene.upper.fraction == Float(weapon == .handgun ? 850 : 748) / 4096)
        #expect(f.scene.effects.flash == nil && f.scene.impact == nil && !f.scene.status.hit)
        #expect(f.scene.status.rounds == 0 && f.scene.status.reserve == 0)
        #expect(f.scene.dogs.map { $0.hp } == [210,210])
        f.advance(1)
        #expect(f.scene.sound == nil && f.scene.status.rounds == 0)
    }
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
@Test func combatActionPolls() {
    func replay(_ pattern: String) -> [SIMD3<Int>] {
        var input = AttackHistory()
        return pattern.map { key in
            _ = input.poll(down: key == "1", aimedGun: false)
            return [input.held, input.attacking, input.shooting]
        }
    }
    let start: [SIMD3<Int>] = [[1,0,0],[3,0,0],[7,0,0]]
    let decay: [SIMD3<Int>] = [[30,2,0],[28,0,0],[24,0,0],[16,0,0],[0,0,0]]
    #expect(replay("111000") == start + [[0,0,1],[0,0,2],[0,0,0]])
    #expect(replay("111100000") == start + [[15,1,0]] + decay)
    #expect(replay("1111100000") == start + [[15,1,0],[31,3,0]] + decay)
    #expect(replay("1011100100") == [[1,0,0],[0,0,1],[0,0,2],[1,0,0],[3,0,0],
                                    [0,0,1],[0,0,2],[1,0,0],[0,0,1],[0,0,2]])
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
        for start in [48, 52] { // after poll 10 or immediately before poll 11
            var f = RangeFixture(distance: 10)
            f.tap(.select(.pipe))
            f.scene.key(.aim, down: true)
            f.advance(start)
            #expect(f.scene.phase == .aiming)
            f.scene.key(.attack, down: true)
            f.advance(67 - start) // polls 11, 12 and 13 at 53, 58 and 63
            #expect(f.scene.phase == .aiming)
            if polls == 3 { f.scene.key(.attack, down: false) }
            f.advance(1)
            let light = polls == 3
            #expect(f.scene.phase == (light ? .swing : .heavy))
            #expect(f.scene.upper.frame == 579)
            if polls == 5 { f.advance(4) } // poll 15 at 72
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
        f.advance(36) // 579 at t=33, accept on 34, two link ticks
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
    let body = BodyVolume(center: [0,0,-7], bottom: -2, top: 2, radius: 2)
    let trace = CombatTrace(bodies: [body], collision: RangeFixture(distance: 7).collision)
    var random = CombatRandom()
    let ray = GunRay(origin: .zero, yaw: 0, pitch: 1024)
    let hits = random.fire(weapon: .shotgun, ray: ray, aimTime: 0, target: ShotTarget(deltaQ12: [0,0,28672]), trace: trace)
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
    let body = BodyVolume(center: [0,0.6,2], bottom: 0.3, top: 0.8, radius: 0.25)
    let trace = CombatTrace(bodies: [body], collision: f.collision)
    var stream = CombatRandom()
    let ray = GunRay(origin: [0,205.0/256,0], yaw: 2048, pitch: 959)
    let hits = stream.fire(weapon: .shotgun, ray: ray, aimTime: 0, target: ShotTarget(deltaQ12: [0,0,8192]), trace: trace)
    let rolls = [3864,4146,4344,4498]
    let points: [SIMD3<Float>] = [[-23,92,452],[3,138,449],[-39,184,461],[38,113,462]]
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

// ae9ba34 EUR Player 2395–2510, 7015–7429, 8160–8171 and
// func_8007FB94. PAL MAP0_S00 +0x38/+0x3c, status_2 210–213.
// Unlocked, Q12 delta 164. The 10/s link takes three polls. The 15/s
// active row advances 2460 units per poll, reaching +14 on the 24th
// or +12 on the 20th. The next control pass sees the terminal key.
@Test func combatDamageRecovery() {
    for (heading, start, end, terminal) in [(0,737,751,27), (1024,777,789,23),
                                             (2048,718,732,27), (3072,758,770,23)] {
        var hurt = PlayerInjury()
        hurt.contact(10 * 4096, from: 0)
        #expect(hurt.health == 409600 && hurt.animation == nil)
        #expect(hurt.receive(heading: heading, changingGait: false) == true)
        #expect(hurt.health == 327680 && hurt.attacker == nil)
        for poll in 1...terminal {
            if poll == 7 {
                hurt.contact(9 * 4096, from: 1)
                #expect(hurt.receive(heading: heading + 1024, changingGait: false) == false)
                #expect(hurt.health == 253952)
            }
            #expect(hurt.advance(delta: 164) == nil)
            if poll == 2 { #expect(hurt.animation?.blend == 3280) }
            if poll == 3 { #expect(hurt.animation?.active == true && hurt.animation?.key == start) }
            if poll == 4 { #expect(hurt.animation?.time == 2460) }
            if poll == 7 { #expect(hurt.animation?.key == start + 2) }
            if poll == terminal - 1 { #expect(hurt.animation?.key == end - 1) }
        }
        #expect(hurt.animation?.key == end && hurt.reacting)
        #expect(hurt.advance(delta: 0) == nil && hurt.reacting)
        _ = hurt.advance(delta: 164)
        #expect(!hurt.reacting && hurt.protection == terminal * 164)
        // The flag suppresses Groaner_ControlRunForward's next jump.
        // Expiry is strict > 2.5 seconds, not >= or the end of the clip.
        _ = hurt.advance(delta: 10239 - terminal * 164)
        #expect(hurt.protection == 10239)
        _ = hurt.advance(delta: 1)
        #expect(hurt.protection == 10240)
        _ = hurt.advance(delta: 1)
        #expect(hurt.protection == nil)
    }
    let edges = [(512,737,777), (1536,777,718), (2560,718,758), (3584,758,737)]
    for (angle, before, at) in edges {
        #expect(PlayerInjury.reaction(angle - 1).keys.lowerBound == before)
        #expect(PlayerInjury.reaction(angle).keys.lowerBound == at)
        #expect(PlayerInjury.reaction(angle + 1 - 4096).keys.lowerBound == at)
    }
    for excess in [0,1] {
        var fatal = PlayerInjury()
        fatal.contact(30 * 4096, from: 0)
        fatal.contact(20 * 4096 + excess, from: 1)
        #expect(fatal.receive(heading: 0, changingGait: true) == false)
        #expect(fatal.attacker == 1 && fatal.pending == 50 * 4096 + excess)
        #expect(fatal.receive(heading: 0, changingGait: false) == true)
        #expect(fatal.hp == 0 && fatal.health == -excess)
        #expect(fatal.animation?.key == 678 && !fatal.reacting)
        var cues: [Int] = []
        for poll in 1...95 {
            if let cue = fatal.advance(delta: 164) {
                cues.append(poll)
                #expect(cue == (poll == 34 ? .collapse : .ground))
            }
        }
        // 3 link + ceil(12 or 32 * 4096 / 1640) + one reading poll.
        #expect(cues == [34,84] && fatal.animation?.key == 713)
    }
}

// ae9ba34 EUR GameState_InGame_Update 161–183, Combat_HitApply,
// Player_Update 885–928, Player_ReceiveDamage and Player_ExtraStateSet.
// Inject the NPC's queued, already rolled contact after player processing
// on t-1, t or t+1. The poll at t can commit only in the latter two cases.
// This isolates the interruption from the leap geometry and random draws.
@Test func combatActionInterruption() {
    func interrupt(_ f: inout RangeFixture, at contact: Int) {
        let hp = f.scene.hp
        f.scene.injury.contact(10 * 4096, from: 1)
        #expect(f.scene.hp == hp)
        f.advance(1)
        #expect(f.scene.hp == hp - 20 && f.scene.reacting)
        #expect(f.scene.phase == .lowered && f.scene.target == nil)
        #expect(f.scene.sound == nil && f.scene.spatial.filter { $0.cue == .bite }.count == 1)
        #expect(f.scene.injury.animation?.key == 718)
        // The player clock retains the fractional Q12 remainder. Use
        // absolute rational ticks to locate link and terminal boundaries.
        func tick(_ start: Int, elapsed: Int) -> Int {
            ((start * 4096 / 120 + elapsed) * 120 + 4095) / 4096
        }
        let linked = tick(contact, elapsed: 410)
        let terminal = tick(linked, elapsed: 3823) // ceil(14 * 4096/15)
        f.advance(terminal - contact - 1, controls: [.left])
        #expect(f.scene.fullBody?.frame == 732 && f.player.action == .idle)
        f.advance(1, controls: [.left])
        #expect(!f.scene.reacting && f.player.action == .idle)
        f.advance(1, controls: [.left])
        #expect(f.player.action == .turnLeft && f.scene.phase == .lowered)
    }

    for shift in -1...1 {
        let committed = shift >= 0
        for weapon in [Weapon.handgun, .shotgun] {
            let pistol = weapon == .handgun
            let n = pistol ? 15 : 6
            let t = 51 + shift
            var shot = RangeFixture(distance: 2, second: [-5.5,-120])
            shot.scene.ammunition.unlimited = false
            shot.tap(.select(weapon))
            shot.tap(.attack)
            shot.advance(t)
            #expect((shot.scene.sound == .attack(weapon)) == (shift == 0))
            #expect((shot.scene.effects.flash != nil) == committed)
            #expect((shot.scene.dogs[0].hp < 210) == committed)
            let after = shot.scene.dogs[0].healthQ12
            interrupt(&shot, at: t)
            #expect(shot.scene.status.rounds == (committed ? n-1 : n))
            #expect(shot.scene.status.reserve == n && shot.scene.dogs[0].healthQ12 == after)

            // After selection, R requests a reload. The two link ticks
            // precede 213 or 255 active updates, then the transfer.
            var transfer = RangeFixture(distance: 25, second: [-5.5,-120])
            transfer.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [
                weapon: .init(loaded: n-2, reserve: 1)
            ])
            let when = (pistol ? 217 : 259) + shift
            transfer.tap(.select(weapon))
            transfer.advance(1)
            transfer.tap(.reload)
            transfer.advance(when - 1)
            // Selection and manual reload use separate key events.
            #expect(transfer.scene.status.reloading == (shift <= 0))
            transfer.advance(1)
            #expect(transfer.scene.status.reloading == !committed)
            interrupt(&transfer, at: when + 1)
            #expect(transfer.scene.status.rounds == (committed ? n-1 : n-2))
            #expect(transfer.scene.status.reserve == (committed ? 0 : 1))
            #expect(!transfer.scene.status.reloading)
        }
        for stomp in [false,true] {
            var f = RangeFixture(distance: 0.6, health: 165, second: [-5.5,-120])
            f.tap(.attack)
            f.advance(270)
            f.scene.key(.attack, down: true)
            if !stomp { f.scene.key(.attack, down: false) }
            let start = stomp ? 288 : 279
            f.advance(start - 270)
            f.scene.key(.attack, down: false)
            let delay = (stomp ? 74 : 105) + shift
            f.advance(delay)
            #expect((f.scene.dogs[0].hp == 0) == committed)
            #expect(f.scene.spatial.contains { $0.cue == .finish } == (shift == 0))
            interrupt(&f, at: start + delay)
            #expect((f.scene.dogs[0].hp == 0) == committed)
            #expect(f.scene.status.rounds == 14)
        }
    }
}

@Test func combatBiteAndDeath() {
    var f = RangeFixture(distance: 0.55)
    // Isolated EUR Anim_BlendLinear / Anim_PlayOnce with PAL tracks,
    // starting windup at t=2. Key 214 at t=47, key 222 at t=88.
    f.advance(87)
    #expect(f.scene.dogs[0].sample.frame == 221)
    #expect(f.scene.hp == 100)
    f.advance(1)
    // Groaner_ControlJumpAttack reads this key on the next update.
    #expect(f.scene.dogs[0].sample.frame == 222)
    #expect(f.scene.injury.pending == 0)
    f.advance(1)
    #expect(f.scene.hp == 100 && f.scene.injury.pending == 43580)
    #expect(!f.scene.spatial.contains { $0.cue == .bite })
    f.advance(1)
    #expect(f.scene.hp == 79 && f.scene.injury.health == 409600 - 2 * 43580)
    #expect(f.scene.spatial.map { $0.cue } == [.bite] && f.scene.noise == 32)
    #expect(f.scene.fullBody?.frame == 718 && f.scene.actionBlend < 1)
    // Host Q12 elapsed from t=89. Link ends at 101, final key 213.
    f.advance(10)
    #expect(f.scene.actionBlend < 1 && f.scene.injury.pending == 0)
    f.advance(1)
    #expect(f.scene.actionBlend == 1 && f.scene.fullBody?.frame == 718)
    f.advance(111)
    #expect(f.scene.fullBody?.frame == 731)
    f.advance(1)
    #expect(f.scene.reacting && f.scene.fullBody?.frame == 732)
    f.advance(1)
    #expect(f.scene.fullBody == nil)
    for _ in 0..<170 {
        f.advance(1)
        #expect(!f.scene.dogs.contains { $0.attacking })
    }
    for _ in 0..<12000 where f.scene.hp > 0 { f.advance(1) }
    #expect(f.scene.fall?.frame == 678)
    var sounds: [CombatCue] = []
    for _ in 0..<450 {
        let before = f.scene.fall?.frame
        f.advance(1)
        for event in f.scene.spatial {
            #expect(before == (event.cue == .collapse ? 690 : 710))
            sounds.append(event.cue)
        }
    }
    #expect(sounds == [.collapse,.ground])
    #expect(f.scene.hp == 0 && f.scene.fall?.frame == 713)
    f.tap(.attack)
    f.advance(80)
    #expect(f.scene.status.rounds == 15)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCrashSite() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let map = try disc.map(.opening, loadStory: false)
    #expect(map.media == nil && map.cheryl == nil)
    // PAL BG/THRFF03.IPD. Column 15, rows 11–14. Cylinder 2
    // (shape 88) is centred at (-2427,37514) with radius 38.
    // Edge 15 runs from (-2560,37120) to (-2303,37121) at Y -38.
    let street = CombatTrace(bodies: [], collision: TownCollision(map: map))
    for height in [38,39,256] {
        let from = SIMD3<Float>(-2427,Float(height),-36500) / 256
        let hit = try #require(street.contact(from: from, along: [0,0,-8]))
        let distance = height == 38 ? 620 : 976
        #expect(hit.object == .street(chunk: 4, shape: height == 38 ? 15 : 88))
        #expect(hit.distance == distance)
        #expect(hit.point * 256 == SIMD3<Float>(-2427,Float(height),-36500-Float(distance)))
    }
    let reverse = try #require(street.contact(from: SIMD3<Float>(-2427,256,-38500) / 256, along: [0,0,8]))
    #expect(reverse.object == .street(chunk: 4, shape: 88))
    #expect(reverse.distance == 948)
    #expect(reverse.point * 256 == [-2427,256,-37552])
    let world = try World(map: map, combatAssets: CombatAssets(disc))
    try checkStreetCamera(world, map: map)
    checkStreetReserve(world)
    checkStreetBarrier(map)
    checkStreetSteps(world)
    checkStreetGait(world)
    checkStreetRunRelease(world)
    checkCombatRestart(world)
    try checkStreetExchange(world)
    checkStreetRetreat(world)
}

private func checkCombatRestart(_ original: World) {
    var world = original
    world.setUnlimitedAmmunition(false)
    for (mode, seed) in [(CombatDifficulty.easy,UInt32(3052196542)), (.hard,2817757344), (.normal,2817757344)] {
        var settings = CombatRules(difficulty: mode, laterTown: mode != .normal)
        settings.extraAutoAiming = mode == .normal
        world.reset(combatRules: settings)
        #expect(world.combat?.status.rules == settings)
        #expect(world.combat?.injury.difficulty == mode)
        #expect(world.combat?.random.seed == seed)
        world.combatKey(.aim, down: true)
        world.advance(seconds: 0.3, controls: [], running: false)
        world.reset()
        #expect(world.combat?.status.rules == settings)
        #expect(world.combat?.status.reserve == 15)
        #expect(world.combat?.aimRules.extraAutoAiming == settings.extraAutoAiming)
        #expect(world.combat?.random.seed == seed)
        #expect(world.combat?.phase == .lowered)
        #expect(world.combat?.dogs.map { $0.healthQ12 } == (mode == .easy ? [887122,875490] : [887122,883446]))
    }
}

private func checkStreetReserve(_ world: World) {
    var limited = world
    limited.setUnlimitedAmmunition(false)
    #expect(limited.combat?.status.reserve == 15)
    limited.combatKey(.select(.shotgun), down: true)
    limited.advance(seconds: 1.0/60, controls: [], running: false)
    #expect(limited.combat?.status.reserve == 6)
    limited.reset()
    #expect(limited.combat?.status.reserve == 15)
    limited.setUnlimitedAmmunition(true)
    #expect(limited.combat?.status.reserve == nil && limited.combat?.status.unlimited == true)
}

private func checkStreetBarrier(_ map: MapScene) {
    // Keep the PAL street floor, insert a short transverse barrier
    // and check the whole route, including the first legal windup.
    let fence = StreetBarrier(start: [-6.25,-148], end: [-4.75,-148], radius: 0.1, height: 2)
    let arena = TownCollision(map: MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [],
                                            barriers: [fence], foliage: nil, location: .opening,
                                            batches: map.batches, instances: 0))
    let goal: SIMD3<Float> = [-5.5,0,-151]
    var decisions = CombatRandom()
    var dog = Groaner([-5.5,-146], collision: arena, stats: GroanerStats(healthQ12: 210*4096, speedQ12: 3276))
    var time = NativeSteps()
    var passedEnd = false
    for _ in 0..<1200 {
        dog.advance(time.next(), towards: goal, awake: true, canAttack: true, collision: arena, random: &decisions)
        if abs(dog.position.z + 148) < 0.1 {
            #expect(abs(dog.position.x + 5.5) > 0.85)
            passedEnd = true
        }
        if dog.attacking {
            #expect(!arena.obstructed(from: dog.position, to: goal))
            break
        }
    }
    #expect(passedEnd && dog.attacking)
}

private func checkStreetSteps(_ world: World) {
    var steps = world
    var contacts = [Int]()
    for _ in 0..<125 {
        steps.advance(seconds: 1.0/120, controls: [.forward], running: false)
        if let step = steps.combat?.spatial.first(where: { $0.cue == .concrete }) {
            contacts.append(steps.visiblePlayer?.locomotion?.contact.key ?? -1)
            #expect(step.volume == 0.25)
            #expect((0...31).contains(Int(steps.combat?.noise ?? 255)))
        }
    }
    #expect(contacts == [6,18])
    var run = world
    var runContacts = [Int]()
    for _ in 0..<80 {
        run.advance(seconds: 1.0/120, controls: [.forward], running: true)
        if let step = run.combat?.spatial.first(where: { $0.cue == .concrete }) {
            runContacts.append(run.visiblePlayer?.locomotion?.contact.key ?? -1)
            #expect(step.volume == 0.5 && step.fine >= 161)
            #expect((96...159).contains(Int(run.combat?.noise ?? 0)))
        }
    }
    #expect(runContacts == [31,41])
}

private func checkStreetRunRelease(_ initial: World) {
    var world = initial
    world.combatKey(.select(.blaster), down: true)
    for _ in 0..<20 { world.advance(seconds: 1.0 / 60, controls: [.forward], running: true) }
    #expect(world.visiblePlayer?.action == .run)
    for _ in 0..<60 { world.advance(seconds: 1.0 / 60, controls: [], running: true) }
    #expect(world.visiblePlayer?.speed == 0 && world.visiblePlayer?.action == .idle)
    #expect(world.visiblePlayer?.locomotion?.motion == .idle)
}

private func checkStreetGait(_ world: World) {
    var walking = world
    for _ in 0..<12 { walking.advance(seconds: 1.0 / 60, controls: [.forward], running: false) }
    #expect(walking.visiblePlayer?.action == .walk && walking.combat?.overlay == nil)
    // With Shift from update 25, walk first reaches key 10 on 54.
    // The following update links to run at 36. Controller input for
    // aiming is masked through update 67 (alpha 4090 on 66).
    for _ in 25...54 { walking.advance(seconds: 1.0 / 120, controls: [.forward], running: true) }
    #expect(walking.visiblePlayer?.action == .walk && walking.visiblePlayer?.locomotion?.key == 10)
    walking.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
    #expect(walking.visiblePlayer?.action == .run && walking.combat?.overlay == nil)
    walking.combatKey(.aim, down: true)
    #expect(walking.visiblePlayer?.changingGait == true)
    for tick in 56...67 {
        walking.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
        #expect(walking.combat?.overlay == nil)
        if tick == 66 { #expect(walking.visiblePlayer?.locomotion?.alpha == 4090) }
    }
    #expect(walking.visiblePlayer?.changingGait == false && walking.visiblePlayer?.locomotion?.key == 36)
    for tick in 68...99 {
        walking.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
        #expect(walking.combat?.overlay == nil)
        if tick == 88 { #expect(walking.visiblePlayer?.locomotion?.gaitKey == 20) }
    }
    #expect(walking.visiblePlayer?.locomotion?.key == 20)
    walking.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
    #expect(walking.combat?.phase == .raising && walking.combat?.overlay == nil)
    walking.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
    #expect(walking.combat?.overlay?.next == 570)
}

private func checkStreetExchange(_ initial: World) throws {
    var world = initial
    let spawn = world.visiblePlayer?.position
    #expect(world.blackOpacity == 0 && !world.inCutscene && world.cheryl == nil)
    let initialHealth = try #require(world.combat?.dogs.map { $0.healthQ12 })
    var slowDisplay = world
    var fastDisplay = world
    func play(_ world: inout World, hz: Int) -> [CombatSound] {
        world.combatKey(.attack, down: true)
        var cues: [CombatSound] = []
        for _ in 0..<(hz * 15) {
            world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
            cues += world.combat?.sounds ?? []
        }
        return cues
    }
    let at30 = play(&slowDisplay, hz: 30)
    let at120 = play(&fastDisplay, hz: 120)
    world.combatKey(.attack, down: true)
    var at60: [CombatSound] = []
    var interrupted = false
    for _ in 0..<900 {
        world.advance(seconds: 1.0 / 60, controls: [], running: false)
        at60 += world.combat?.sounds ?? []
        if let combat = world.combat, combat.reacting {
            interrupted = true
            #expect(combat.overlay == nil && combat.target == nil)
        }
    }
    #expect(interrupted)
    #expect(at30 == at60 && at60 == at120)
    #expect(fastDisplay.combat?.status == world.combat?.status)
    #expect(fastDisplay.combat?.dogs.map { $0.position } == world.combat?.dogs.map { $0.position })
    #expect(world.combat?.effects.stains.isEmpty == false)
    #expect(world.combat?.effects.stains == slowDisplay.combat?.effects.stains)
    // A long exchange is an integration check. Which side of Harry a
    // dog ends up on depends on the evolving motion and the AI draws.
    let stationary = try #require(world.combat)
    #expect((1..<100).contains(stationary.hp))
    #expect(stationary.dogs.indices.contains { stationary.dogs[$0].healthQ12 < initialHealth[$0] })
    #expect(stationary.dogs.map { $0.healthQ12 } == fastDisplay.combat?.dogs.map { $0.healthQ12 })
    #expect(stationary.dogs.map { $0.healthQ12 } == slowDisplay.combat?.dogs.map { $0.healthQ12 })

    #expect(world.combat?.status == slowDisplay.combat?.status)
    #expect(world.combat?.upper == slowDisplay.combat?.upper)
    #expect(world.combat?.dogs.map { $0.position } == slowDisplay.combat?.dogs.map { $0.position })
    world.reset()
    #expect(world.combat?.status.enemies == 2 && world.combat?.status.rounds == 15)
    #expect(world.visiblePlayer?.position == spawn)
    #expect(world.combat?.effects.stains.isEmpty == true)
    for _ in 0..<300 {
        world.advance(seconds: 1.0 / 60, controls: [.forward], running: true)
        #expect(!world.inCutscene && world.cheryl == nil)
    }
    let player = try #require(world.visiblePlayer)
    #expect(player.position.z > -144)
    #expect(world.combat?.status.rounds == 15)
}

private func checkStreetRetreat(_ world: World) {
    // Retreat under fire for two seconds, then close on the second
    // slot. The shotgun has a 12 m reach even if the lock lasts longer.
    var retreat = world
    retreat.reset()
    retreat.combatKey(.select(.shotgun), down: true)
    retreat.combatKey(.aim, down: true)
    for _ in 0..<60 { retreat.advance(seconds: 1.0 / 60, controls: [], running: false) }
    retreat.combatKey(.attack, down: true)
    var reloaded = false, reacquired = false
    for tick in 0..<840 {
        // Advance on the last enemy after reloading. Back away
        // once within four metres, as on the first approach.
        var movement: Set<Control> = []
        if tick < 120 {
            movement = [.backward]
        } else if let c = retreat.combat, !c.status.reloading,
                  let h = retreat.visiblePlayer, let dog = c.dogs.first(where: { $0.hp > 0 }) {
            movement = simd_distance(h.groundPosition, dog.point) < 4 ? [.backward] : [.forward]
        }
        retreat.advance(seconds: 1.0 / 60, controls: movement, running: false)
        if retreat.combat?.status.reloading == true { reloaded = true }
        if reloaded && retreat.combat?.target == 1 { reacquired = true }
    }
    #expect(reloaded && reacquired)
    #expect(retreat.combat?.status.enemies == 0)
    #expect((retreat.combat?.hp ?? 0) > 0)
}

// ae9ba34 EUR rng.c + player_control.c Rng_RandQ12, seed 1514.
// Start with the top 15 bits of each LCG state, XOR with twice that value.
@Test func combatSpreadAndContact() {
    var random = CombatRandom()
    #expect((0..<4).map { _ in random.randomQ12() } == [1918,2814,2436,3555])
    #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0,0,8192])) == 0)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 2048, target: ShotTarget(deltaQ12: [0,0,16384])) == 60)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 2048, target: ShotTarget(deltaQ12: [0,0,16425])) == 60)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 5120, target: nil) == 68)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 8192, target: ShotTarget(deltaQ12: [0,0,20480])) == 17)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 12288, target: ShotTarget(deltaQ12: [0,0,20480])) == 17)

    // First random pair scales the initial 119 to 55 then 37 angle
    // units. At six metres the vertical miss exceeds 0.30 m. Holding
    // for two seconds reduces the same offset to four units.
    // Isolate only those draws with a fixed Q8 ray and body.
    let six = BodyVolume(center: [0,0.6,6], bottom: 0.3, top: 0.8, radius: 0.25)
    let line = CombatTrace(bodies: [six], collision: RangeFixture(distance: 6).collision)
    let gun = GunRay(origin: [0,205.0/256,0], yaw: 2048, pitch: 1002)
    for aimTime in [0,8192] {
        var stream = CombatRandom()
        let hits = stream.fire(weapon: .handgun, ray: gun, aimTime: aimTime, target: ShotTarget(deltaQ12: [0,0,24576]), trace: line)
        #expect(hits.map { $0.damage } == (aimTime == 0 ? [] : [371900]))
    }
    var careful = RangeFixture(distance: 6)
    careful.scene.key(.aim, down: true)
    careful.advance(309)
    careful.tap(.attack)
    careful.advance(11)
    #expect(careful.scene.dogs[0].hp < 210)

    let body = BodyVolume(center: [0,0.5,-4], bottom: 0.3, top: 0.8, radius: 0.25)
    #expect(body.contact(from: [0,1,0], along: [0,0,-12]) == nil)
    #expect(body.contact(from: [0,0.5,0], along: [0,0,-12]) == 0.3125)
    let collision = RangeFixture(distance: 5).collision
    let farther = BodyVolume(center: [0,0.5,-7], bottom: 0.3, top: 0.8, radius: 0.25)
    let trace = CombatTrace(bodies: [farther, body], collision: collision)
    #expect(trace.first(from: [0,0.5,0], along: [0,0,-12])?.index == 1)
    #expect(trace.lock(from: [0,0.5,0], yaw: 0, previous: nil, search: AimRules().raise)?.index == 1)
    #expect(trace.lock(from: [0,0.5,0], yaw: .pi / 3, previous: 1, search: AimRules().raise)?.index == nil)
    // weapon_data.c, 12 m reach. Collision_HitAlphaGet rejects
    // tangency when the last point is exactly one radius away.
    for q8 in 3135...3137 {
        let cylinder = BodyVolume(center: [0,0.5,-Float(q8)/256], bottom: 0.3, top: 0.8, radius: 0.25)
        let ray = CombatTrace(bodies: [cylinder], collision: collision)
        #expect((ray.first(from: [0,0.5,0], along: [0,0,-12]) != nil) == (q8 < 3136))
    }
    let near = BodyVolume(center: [1,0.5,-2], bottom: 0.3, top: 0.8, radius: 0.25)
    let pair = CombatTrace(bodies: [near, body], collision: collision)
    #expect(pair.lock(from: [0,0.5,0], yaw: 0, previous: nil, search: AimRules().raise)?.index == 1)
    #expect(pair.lock(from: [0,0.5,0], yaw: 0, previous: 0, search: AimRules().raise)?.index == 0)
    #expect(pair.lock(from: [0,0.5,9], yaw: 0, previous: nil, search: AimRules().raise)?.index == nil)
}

private let particleCamera = CameraPose(position: .zero, yaw: 0, pitch: 0)
private func pavement(_ point: SIMD2<Int>) -> BloodSurface { BloodSurface(height: 0, material: 1) }

@Test func combatFloorBlood() {
    // func_800611C0 (ae9ba34), Q12 age 408 per tile, radius capped at size << 5.
    func mark(_ age: Int) -> CombatEffects.Stain {
        CombatEffects.Stain(slot: 0, position: .zero, pattern: 8, size: 12, time: age)
    }
    #expect(mark(407).column == 0 && mark(407).row == 0)
    #expect(mark(408).row == 1 && mark(408).radius == 96.0/4096)
    #expect(mark(409).row == 1)
    #expect(mark(1632).radius == 384.0/4096)
    #expect(mark(3264).row == 7 && mark(3264).radius == 384.0/4096)

    let impact = SIMD3<Float>(0,1,0)
    var flat = CombatEffects(), random = CombatRandom()
    flat.hit(at: impact, size: 2, owner: 0, anchor: impact, camera: particleCamera,
             surface: pavement, random: &random)
    var edge = flat, edgeRandom = random
    #expect(flat.stains.isEmpty)
    var taps = 0
    for _ in 0..<50 {
        let step = CombatStep(vCount: 625)
        flat.advance(step, camera: particleCamera, surface: pavement, random: &random) { _ in impact }
        edge.advance(step, camera: particleCamera, surface: { _ in
            taps += 1
            return BloodSurface(height: taps == 4 ? 820 : 0, material: 1)
        }, random: &edgeRandom) { _ in impact }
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

// ae9ba34 EUR Groaner_Init, sharedFunc_800E33DC_2_s00, Groaner_ControlStun.
// Use the first three LCG outputs (26962, 19794, 15330) at Normal, flag 134 clear.
@Test func combatDirectionalKnockdown() {
    var random = CombatRandom()
    let stats = GroanerStats(random: &random)
    #expect(stats.healthQ12 == 210 * 4096 + 26962)
    #expect(stats.speedQ12 == (4322 * 3276) >> 12)
    let collision = RangeFixture(distance: 4).collision
    // Isolated EUR Anim_BlendLinear and Anim_PlayOnce, PAL +0x254f8.
    // 16/s front/right entry takes 8 updates. Left uses 32/s (4).
    for (heading, recoil, fall, duration, stunned, death) in [
        (Float.pi, 19, 39, 151, 78, 0), (-Float.pi / 2, 114, 134, 128, 165, 94),
        (Float.pi / 2, 268, 288, 124, 319, 244)
    ] {
        var time = NativeSteps()
        var dog = Groaner([0,0], collision: collision, stats: stats)
        dog.hit(damageQ12: stats.healthQ12 - 100 * 4096 - 1, heading: heading)
        #expect(dog.sample.next == recoil && dog.control == .recoil)
        dog.hit(damageQ12: 1, heading: heading)
        #expect(dog.sample.next == fall && dog.playback.linking)
        for _ in 1..<duration {
            dog.advance(time.next(), towards: [0,0,-2], awake: true, canAttack: true,
                        collision: collision, random: &random)
        }
        #expect(dog.phase == .fall)
        dog.advance(time.next(), towards: [0,0,-2], awake: true, canAttack: true,
                    collision: collision, random: &random)
        #expect(dog.sample.next == stunned && dog.hp == 100 && dog.playback.alpha == 0)
        dog.hit(damageQ12: 100 * 4096, heading: 0)
        #expect(dog.phase == .stunned)
        dog.advance(time.next(), towards: [0,0,-2], awake: true, canAttack: true,
                    collision: collision, random: &random)
        #expect(dog.sample.next == death && dog.phase == .dying)
        #expect(dog.collidable)
        dog.advance(time.next(), towards: [0,0,-2], awake: true, canAttack: true,
                    collision: collision, random: &random, targeted: true)
        #expect(dog.collidable && dog.healthQ12 == 0)
        dog.advance(time.next(), towards: [0,0,-2], awake: true, canAttack: true,
                    collision: collision, random: &random)
        #expect(!dog.collidable && dog.healthQ12 == -1)
    }
}

// Player_UpperBodyMainUpdate 4302–4326 reads attack before shoot.
// After tick 270 the next four nominal polls are 274, 279, 284, 288.
@Test func combatFinishingWindows() {
    for polls in [1,3,4,5] {
        let stomp = polls >= 4
        var f = RangeFixture(distance: 0.6, health: 165)
        f.tap(.attack)
        f.advance(270)
        #expect(f.scene.dogs[0].phase == .stunned)
        #expect(f.scene.dogs[0].hp > 0)
        f.scene.key(.attack, down: true)
        // The keyboard adapter retains a tap shorter than a poll.
        if polls == 1 { f.scene.key(.attack, down: false) }
        f.advance(polls == 1 ? 8 : 17)
        #expect(f.scene.fullBody == nil)
        if polls == 3 { f.scene.key(.attack, down: false) }
        f.advance(1)
        #expect(f.scene.fullBody?.frame == (stomp ? 485 : 457))
        if polls == 5 { f.advance(5) }
        f.scene.key(.attack, down: false)
        // The 5/s link discards overshoot. Isolated Anim_BlendLinear and
        // Anim_PlayOnce at floor(t * 4096 / 120) reach the active row at
        // +25. Base t=279 for one poll, t=288 otherwise. The key is read
        // by func_80070DF0 one update after first appearing on screen.
        let request = stomp ? 74 : (polls == 1 ? 105 : 104)
        f.advance(24 - (polls == 5 ? 5 : 0))
        #expect(f.scene.actionBlend == 4095.0 / 4096)
        f.advance(1)
        #expect(f.scene.actionBlend == 1)
        f.advance(request - 27)
        #expect(f.scene.fullBody?.frame == (stomp ? 492 : 469))
        #expect(f.scene.dogs[0].hp > 0)
        f.advance(1)
        #expect(f.scene.fullBody?.frame == (stomp ? 493 : 470))
        #expect(f.scene.dogs[0].hp > 0)
        f.advance(1)
        #expect(f.scene.fullBody?.frame == (stomp ? 493 : 470))
        #expect(f.scene.dogs[0].hp == 0)
        #expect(f.scene.spatial.contains { $0.cue == .finish })
        #expect(f.scene.status.rounds == 14)
        f.advance(1)
        #expect(!f.scene.spatial.contains { $0.cue == .finish })
    }
}

@Test func combatJumpExclusionAndTiming() {
    var f = RangeFixture(distance: 1, second: [-5,-146])
    f.advance(2)
    #expect(f.scene.dogs.map { $0.phase } == [.windup,.circle])
    f.advance(38)
    #expect(f.scene.dogs[0].playback.motion == .windup)
    f.advance(1)
    #expect(f.scene.dogs[0].playback.motion == .jump && f.scene.dogs[0].sample.frame == 362)
    f.advance(5)
    #expect(f.scene.dogs[0].playback.linking)
    f.advance(1)
    #expect(f.scene.dogs[0].sample.frame == 214)
    // Control requests the jump sound on t=42. Add 1228 Q12 units.
    f.advance(30)
    #expect(f.scene.spatial.allSatisfy { $0.cue != .leap })
    f.advance(1)
    #expect(f.scene.spatial.contains { $0.cue == .leap })
    for _ in 0..<240 {
        f.advance(1)
        #expect(f.scene.dogs.filter { $0.attacking }.count <= 1)
    }
    #expect(f.scene.hp == 100)
}

@Test func combatAimSwitch() {
    // The second target is 90 degrees to Harry's right, outside
    // mode 0's 50 degrees but inside the mode 1/2 search.
    var f = RangeFixture(distance: 5, second: [-10.5,-151])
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
    for (press, keys, chains) in [(53, [640,641], false), (58, [641,642], true),
                                  (68, [642,643], true), (96, [647,648], true),
                                  (101, [648,649], false)] {
        var f = RangeFixture(distance: 1)
        f.tap(.select(.pipe))
        f.tap(.attack)
        f.advance(press - 1)
        f.scene.key(.attack, down: true)
        f.advance(1)
        f.scene.key(.attack, down: false)
        let poll = press * 25 / 120
        let incoming = [1,2].map { offset -> Int in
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
    let dog = ActorCylinder(point: [0.2,0], bottom: 0.2, top: 1.1, radius: 0.14)
    #expect(street.sweep(dog, offset: .zero, actors: [harry]).offset == [256,0,0])
    #expect(street.sweep(harry, offset: .zero, actors: [dog]).offset == [-256,0,0])
    let overhead = ActorCylinder(point: [0.2,0], bottom: 1.63, top: 2, radius: 0.14)
    #expect(street.sweep(overhead, offset: .zero, actors: [harry]).offset == .zero)
}

private func aimBody(_ point: SIMD3<Float>) -> BodyVolume {
    BodyVolume(center: point, bottom: point.y - 0.1, top: point.y + 0.1, radius: 0.1)
}

// ae9ba34 EUR, func_8005CD38 and player_control.c 3861, 4436.
// Q6 ranges 320 and floor(sqrt(2 * 64²)) = 90. The second actor
// lies behind the 3 m centre. Its rise equals the truncated planar
// range, so ratan2(90, -90) = 1536. The first has zero bearing error.
@Test func combatForwardSearch() {
    let rules = AimRules(extraAutoAiming: false)
    let origin: SIMD3<Float> = [-5.5, 0.5, -146]
    let actors = [aimBody(origin + [0,0,-5]), aimBody(origin + [1,90.0/64,-1])]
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
        var f = RangeFixture(distance: 5, second: [-6.5,-150])
        f.scene.aimRules.extraAutoAiming = extra
        f.scene.key(.aim, down: true)
        f.advance(1)
        #expect(f.scene.target == (extra ? 1 : 0))
    }
    var pipe = RangeFixture(distance: 5, second: [-6.5,-150])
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
        let body = aimBody(origin + [0,0,-Float(q6)/64])
        let trace = CombatTrace(bodies: [body], collision: collision)
        #expect(trace.lock(from: origin, yaw: 0, previous: nil, search: search)?.index == (q6 <= 640 ? 0 : nil))
    }
    let wall = RangeFixture(distance: 4, blocked: true).collision
    let covered = CombatTrace(bodies: [aimBody(origin + [0,0,-4])], collision: wall)
    #expect(covered.lock(from: origin, yaw: 0, previous: nil, search: search) == nil)
    #expect(covered.lock(from: origin, yaw: 0, previous: 0, search: search) == AimLock(index: 0, pitch: 1024))

    let tied = CombatTrace(bodies: [aimBody([-1,0,-4]), aimBody([1,0,-4])], collision: collision)
    #expect(tied.lock(from: .zero, yaw: 0, previous: nil, search: search)?.index == 0)
    let fallen = CombatTrace(bodies: tied.bodies, collision: collision, flagged: [0])
    #expect(fallen.lock(from: .zero, yaw: 0, previous: nil, search: search)?.index == 1)

    var random = CombatRandom()
    var dog = Groaner([0,0], collision: collision, stats: GroanerStats(healthQ12: 4096, speedQ12: 4096))
    dog.hit(damageQ12: 4096, heading: .pi)
    var time = NativeSteps()
    func step(locked: Bool) {
        dog.advance(time.next(), towards: [0,0,-2], awake: true, canAttack: false,
                    collision: collision, random: &random, targeted: locked)
    }
    func selected() -> Int? {
        let trace = CombatTrace(enemies: [.groaner(dog)], collision: collision) { _ in aimBody([0,0,-2]) }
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
            #expect(visible(rules.raise, [0,0,-2]))
            #expect(visible(rules.raise, [0,0,-4]) == !dark)
            #expect(visible(rules.raise, [1.73,0,-1]) == !extra)
            #expect(visible(rules.raise, [1,0,-1]))
            #expect(visible(rules.moved, [1,0,-1.73]) == !dark)
            #expect(visible(rules.moved, [0,0,-3]))
            #expect(visible(rules.moved, [0,0,-3.015625]) == !dark)
            #expect(visible(rules.sustained, [1,0,-1]))
            #expect(!visible(rules.sustained, [1.73,0,-1]))
            for sign in [-1, 1] {
                let side = rules.change(sign)
                let x = Float(sign)
                #expect(visible(side, [x,0,-1]))
                #expect(!visible(side, [-x,0,-1]))
                #expect(visible(side, [x,0,1]) == !dark)
                #expect(visible(side, [x,0,-4]) == !dark)
            }
            #expect(visible(rules.attack(.handgun), [0,0,-5]) == !dark)
            #expect(visible(rules.attack(.shotgun), [0,0,-4]))
            #expect(visible(rules.attack(.pipe), [0,0,-3]) == !dark)
            var f = RangeFixture(distance: 4)
            f.scene.aimRules = rules
            f.scene.key(.aim, down: true)
            f.advance(1)
            #expect(f.scene.target == (dark ? nil : 0))
        }
    }
    // func_8005D50C. The second bearing is 14°, the third 27°.
    // The third is within 20° of the second, but outside the first.
    let trace = CombatTrace(bodies: [aimBody([0,0,-6]), aimBody([1,0,-4]),
                                     aimBody([1,0,-2]), aimBody([0,1,-1])], collision: arena)
    #expect(trace.refine(0, from: .zero) == AimLock(index: 1, pitch: 1024))
}

// ae9ba34 EUR func_8007F95C, Math_Distance2dCheck. Relative yaw
// probes rotate Harry rather than quantizing the target direction.
// u16(error + 1023) < 2303 admits -1023 through +1279 inclusive.
@Test func combatFinisherSelection() {
    let arena = RangeFixture(distance: 4).collision
    let stats = GroanerStats(healthQ12: 165 * 4096, speedQ12: 4096)
    var first = Groaner([0,-0.75], collision: arena, stats: stats)
    var second = Groaner([0,-0.5], collision: arena, stats: stats)
    second.hit(damageQ12: 80 * 4096, heading: 0)
    func select(_ distance: Int = 3072, height: Int = 0, angle: Int = 0,
                gait: Bool = false, gun: Bool = false, hold: Bool = false) -> FinishingMove? {
        FinishingMove.select(from: [0,Float(height)/4096,0], yaw: -Float(angle) * .pi / 2048,
                             changingGait: gait, aimedGun: gun, held: hold, enemies: [.groaner(first), .groaner(second)]) { dog in
            // Deliberately offset the box and lift its centre above the height gate.
            aimBody([0,1,-Float(distance)/4096 + (dog.point.y + 0.75)])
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
    for angle in [-1024,-1023,-1022,1278,1279,1280] {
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
    f.advance(6) // 278, before the release poll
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
        let actors = [aimBody([x,0,1]), aimBody([-x,0,1]), aimBody([x,0,0])]
        let trace = CombatTrace(bodies: actors, collision: arena)
        let start = x * .pi * 0.75
        let side = trace.lock(from: .zero, yaw: start, previous: 0,
                              search: rules.change(sign), reference: start)
        #expect(side == AimLock(index: 1, pitch: 1024))
        let reverse = trace.lock(from: .zero, yaw: start, previous: 0,
                                 search: rules.change(-sign), reference: start)
        #expect(reverse == AimLock(index: 2, pitch: 1024))

        // Regression on the local 120 Hz clock. A held direction is
        // sampled again once Unk29 ends, even without a new key edge.
        var f = RangeFixture(distance: 5, second: [-5.5 - x * 5,-151])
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
    func replay(_ target: Int, extra: Bool, start: Int = 2048, weapon: Weapon = .handgun,
                delta: Int = 164, fire: Int, expectedBody: [Int] = [], expectedAim: [Int] = []) {
        var state = AimSwitch(body: start, aim: start, weapon: weapon, throughAttack: true)
        state.step(target: target, extra: extra, delta: 0)
        #expect(state.stage == .turning && state.key == 592 && state.body == start)
        let keys = weapon == .handgun ? [582,583,585,586,588,590,591,592] :
                                           [582,583,584,585,586,588,589,590,591,592]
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

    replay(3072, extra: true, fire: 14, expectedBody: Array(repeating: 2048, count: 12),
           expectedAim: [2201,2354,2507,2660,2813,2966,2432,2585,2738,2891,3044,2432])
    replay(1024, extra: true, fire: 14, expectedBody: Array(repeating: 2048, count: 12),
           expectedAim: [1894,1740,1586,1432,1278,1124,1664,1510,1356,1202,1048,1664])
    replay(3072, extra: false, fire: 11,
           expectedBody: [2201,2385,2600,2846,3101,3072,3072,3072,3072],
           expectedAim: [2048,2201,2385,2600,2846,3072])
    replay(1024, extra: false, fire: 11, expectedBody: [1894,1709,1493,1247,991,1024])
    replay(2560, extra: true, start: 1536, fire: 14, expectedAim: [1689,1842,1995,2148])
    replay(512, extra: false, start: 3584, weapon: .shotgun, fire: 13,
           expectedBody: [3737,3921,40,286,541,512])
    replay(512, extra: true, start: 3584, weapon: .shotgun, fire: 14,
           expectedAim: [3737,3890,4043,100,253,406,3968])
    replay(1024, extra: true, delta: 82, fire: 23)
    replay(1024, extra: false, delta: 82, fire: 17)
    // 128 units is inclusive only in the PAL default branch.
    replay(128, extra: true, start: 0, fire: 3, expectedAim: [128])
    replay(128, extra: false, start: 0, fire: 11, expectedBody: [153,128])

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
    let hands: [SIMD3<Float>] = [[0,1,0],[0.125,1,0],[0.125,1,0.125],[0,1,0.125]]
    let centers: [SIMD3<Float>] = [[0.125,1,-1.5],[1.625,1,0.125],[0,2.5,1.625]]
    let pistol: [SIMD3<Float>] = [[0,256,-328],[192,256,0],[32,585,361]]
    let shotgun: [SIMD3<Float>] = [[3,296,-326],[192,276,2],[28,672,359]]
    for i in centers.indices {
        let target = BodyVolume(center: centers[i], bottom: 0, top: 4, radius: 0.25)
        let other = BodyVolume(center: [1,1,0], bottom: 0, top: 4, radius: 0.25)
        let trace = CombatTrace(bodies: [target, i == 1 ? other : nil], collision: arena)
        let facing = Float(i) * .pi / 2
        let rules = AimRules()
        for weapon in [Weapon.handgun, .shotgun] {
            let lock = try #require(trace.lock(from: hands[i], yaw: facing, previous: 0,
                                               search: rules.attack(weapon)))
            let hand = GunRay.joint(hands[i + 1] + SIMD3(repeating: 0.001))
            let ray = trace.gunRay(from: hands[i], hand: hand, yaw: facing, lock: lock, rules: rules)
            #expect(ray.origin == hands[i] && hand == hands[i + 1])
            #expect(ray.yaw == i * 1024)
            #expect(ray.pitch == (i == 2 ? 1536 : 1024))
            var random = CombatRandom()
            let hits = random.fire(weapon: weapon, ray: ray, aimTime: 0, target: ShotTarget(deltaQ12: [0,0,6144]), trace: trace)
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
    #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0,0,12288], fallen: true)) == 32)
    #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0,0,8192]), dark: true) == 144)
}

@Test func combatPronePriority() {
    let center = BodyVolume(center: [0,0.2,-4], bottom: 0, top: 0.3, radius: 0.14)
    let side = BodyVolume(center: [1,0.6,-4], bottom: 0.2, top: 0.8, radius: 0.14)
    let trace = CombatTrace(bodies: [center,side], collision: RangeFixture(distance: 4).collision, flagged: [0])
    #expect(trace.lock(from: [0,1,0], yaw: 0, previous: nil, search: AimRules().raise)?.index == 1)
    #expect(trace.lock(from: [0,1,0], yaw: 0, previous: 0, search: AimRules().raise)?.index == 0)
}

@Test func combatPursuitRays() {
    // ae9ba34, los.c + main/rng.c, seed 1514. The twelve sectors
    // give 22, 54, 60, 96, 125, 167, 208, 234, 249, 281, 311, 339 degrees.
    let origin: SIMD3<Float> = [-5.5,0,-146]
    let target: SIMD2<Float> = [0,-5]
    let clear = PursuitTrace(origin: origin, collision: RangeFixture(distance: 5).collision, actors: [])
    let blocked = PursuitTrace(origin: origin, collision: RangeFixture(distance: 5, blocked: true).collision, actors: [])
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
    let other = ActorCylinder(point: [-5.5,-147], bottom: 0, top: 0.8, radius: 0.2)
    let actor = PursuitTrace(origin: origin, collision: blocked.collision, actors: [other])
    #expect(actor.blocked(yaw: 0, distance: 4096))
    #expect(!actor.wallToPlayer(target))
}

@Test func combatDetectionAndPatrol() {
    // func_8006FD90, MAP2_S00 daylight pair (12288,16384), exponent 2.
    for (angle, limit) in [(0,7), (1024,4), (-1024,4), (2048,3)] {
        for delta in [-1,0,1] {
            let detected = GroanerNavigation.detects(distance: limit * 4096 + delta*64, relative: angle,
                                                     noise: 0, wall: false)
            #expect(detected == (delta <= 0))
        }
    }
    // func_80070360. 200 * 2457 >> 12 = 119. Equality is silent.
    #expect(GroanerNavigation.detects(distance: 118*256, relative: 2048, noise: 200, wall: true))
    #expect(!GroanerNavigation.detects(distance: 119*256, relative: 2048, noise: 200, wall: true))
    let fixture = RangeFixture(distance: 15)
    var dog = fixture.scene.dogs[0]
    var random = CombatRandom()
    var time = NativeSteps()
    func tick(_ distance: Float) {
        dog.advance(time.next(), towards: dog.position - [0,0,distance], awake: true, canAttack: true,
                    collision: fixture.collision, random: &random)
    }
    tick(15)
    #expect(dog.phase == .chase)
    tick(15)
    #expect(dog.phase == .patrol && dog.sample.next == 371)
    tick(15)
    for _ in 4...60 { tick(3) }
    #expect(dog.phase == .patrol && dog.playback.linking)
    tick(3) // The 2/s walk blend is complete. The next poll is t=63.
    #expect(dog.phase == .patrol && dog.sample.frame == 371)
    tick(3)
    #expect(dog.phase == .patrol)
    tick(3)
    #expect(dog.phase == .chase && dog.sample.next == 363)
}

@Test func combatGroupSpacing() {
    // The two Q6 distances adjacent to Q12(1.2) in Groaner_ControlRunForward.
    let f = RangeFixture(distance: 1)
    var time = NativeSteps()
    for units in [76,77] {
        var dog = f.scene.dogs[0]
        var random = CombatRandom()
        for _ in 0..<2 {
            dog.advance(time.next(), towards: dog.position - [0,0,Float(units)/64], awake: true, canAttack: false,
                        collision: f.collision, random: &random)
        }
        #expect(dog.phase == (units == 76 ? .circle : .chase))
    }
}

@Test func combatFootstepNoise() {
    var f = RangeFixture(distance: 15)
    var contacts = [[Int]]()
    for tick in 1...125 {
        f.advance(1, controls: [.right])
        if let step = f.scene.spatial.first(where: { $0.cue == .concrete }) {
            contacts.append([tick, f.player.locomotion?.contact.key ?? -1, Int(f.scene.noise), step.fine])
            #expect(step.volume == 24.0/256)
        }
    }
    // EUR func_8007B924, low pitch at draws 285 and 409. Two idle
    // actors roll growls until ticks 12 and 30, then only pitch. Three updates
    // of blend then 15 keys/s with floor(t * 4096 / 120) elapsed time.
    #expect(contacts == [[61,200,240,47],[92,204,13,65]])
    f.tap(.attack)
    for _ in 1...100 {
        f.advance(1)
        if f.scene.sound == .attack(.handgun) { break }
    }
    #expect(f.scene.sound == .attack(.handgun))
    for value: UInt8 in [200,100,50,25,12,6,3,1,0] {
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
    resting.hit(damageQ12: 70 * 4096, heading: .pi, impulse: [1,0,0])
    #expect(resting.side == .left && resting.phase == .recoil)
    var random = CombatRandom()
    resting.hit(damageQ12: 1, heading: .pi, impulse: [0,1,0])
    var time = NativeSteps()
    resting.advance(time.next(), towards: [0,0,-1], awake: true, canAttack: true, collision: f.collision, random: &random)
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
    let origin = SIMD3<Float>(0,1,0)
    let street = CombatRay.Object.street(chunk: 0, shape: 0)
    func target(_ z: Float) -> BodyVolume {
        BodyVolume(center: [0,1,z], bottom: 0, top: 2, radius: 0.25)
    }
    func check(_ wall: StreetBarrier?, _ object: CombatRay.Object, _ distance: Int,
               far: Float = -7, near: Float = -4) throws {
        let map = MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [],
                           barriers: wall.map { [$0] } ?? [], foliage: nil, location: .opening,
                           batches: [], instances: 0)
        let trace = CombatTrace(bodies: [target(far),target(near)], collision: TownCollision(map: map))
        let hit = try #require(trace.contact(from: origin, along: [0,0,-12]))
        #expect(hit.object == object)
        #expect(hit.distance == distance)
        #expect(hit.point * 256 == SIMD3<Float>(0,256,-Float(distance)))
        var stream = CombatRandom()
        let hits = stream.fire(weapon: .handgun, ray: GunRay(origin: origin, yaw: 0, pitch: 1024),
                               aimTime: 0, target: ShotTarget(deltaQ12: [0,0,8192]), trace: trace)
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
        let point = SIMD2<Float>(Float(x)/256,-2)
        let post = StreetBarrier(start: point, end: point, radius: 0.25, height: 2)
        try check(post, x == 63 ? street : .actor(1), x == 63 ? 501 : 960)
    }
    for y in 255...257 {
        let wall = StreetBarrier(start: [-1,-2], end: [1,-2], radius: 0, height: Float(y)/256)
        try check(wall, y < 256 ? .actor(1) : street, y < 256 ? 960 : 512)
    }
    try check(StreetBarrier(start: [-1,-3.75], end: [1,-3.75], radius: 0, height: 1), street, 960)

    // At half-width a sloped edge rises from 128 to 384, exactly 256.
    var ray = try #require(CombatRay(from: origin, along: [0,0,-12]))
    ray.test(start: [-256,-128,512], end: [256,-384,512], radius: 0, object: street)
    #expect(ray.hit?.point == [0,1,-2])
    var cap = try #require(CombatRay(from: [0,2,0], along: [0,-3,-12]))
    cap.test(BodyVolume(center: [0,0.5,-4], bottom: 0, top: 1, radius: 0.25), index: 0)
    #expect(cap.hit?.distance == 960)
    #expect(cap.hit?.point == SIMD3<Float>(0,256,-1023) / 256)
    #expect(CombatRay(from: origin, along: [0,-2,0]) == nil)
}

// ray.c 435–524. One IPD cell, five coincident posts. Types 0 and
// 12 are transparent. Two solid posts tie in reverse record order.
// A fifth post uses trigger 1 rather than the map's default bit 0.
@Test func combatRayGrid() throws {
    let h = 0x54
    var data = Data(count: h+128)
    func write(_ p: Int, _ value: Int) {
        data[h+p] = UInt8(truncatingIfNeeded: value)
        data[h+p+1] = UInt8(truncatingIfNeeded: value >> 8)
    }
    data[h+11] = 5
    write(24, 48)
    write(28, 512)
    data[h+30] = 1
    data[h+31] = 1
    write(32, 100)
    write(36, 5)
    write(40, 108)
    for (i, flags) in [0,12,1,8,257].enumerated() {
        let p = 48 + i*10
        write(p, flags)
        write(p+2, 256)
        write(p+4, -512)
        write(p+6, 256)
        write(p+8, 64)
    }
    write(104, 5)
    data.replaceSubrange(h+108..<h+113, with: [0,1,4,3,2])
    let grid = try IPDRayGrid(data)
    let map = MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: grid.barriers,
                       rayGrids: [grid], foliage: nil, location: .opening, batches: [], instances: 0)
    let arena = TownCollision(map: map)
    for (flags, index) in [(1,3), (2,4), (3,4)] {
        var ray = try #require(CombatRay(from: [0,1,-1], along: [2,0,0]))
        arena.traceStreet(&ray, triggers: flags)
        #expect(ray.hit?.object == .street(chunk: 0, shape: index))
        // gpu.h gte_ldR13R21 negates packed 0x00001000. R21
        // becomes -1, so the Q8 side is -1 and the chord length
        // truncates to 63. Isolated func_8006EB8C returns 193.
        #expect(ray.hit?.distance == 193)
        #expect(ray.hit?.point == SIMD3<Float>(193,256,-256) / 256)
    }
    write(104, 6)
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }
    write(104, 5)
    data[h+108] = 5
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }
    data[h+108] = 0
    write(106, 1) // Ending surface offset exceeds the empty LUT.
    #expect(throws: FormatError.self) { try IPDRayGrid(data) }
    write(38, 1)
    write(44, 115)
    #expect(throws: FormatError.self) { try IPDRayGrid(data) } // Surface 0 is absent.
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
        BodyVolume(center: SIMD3<Float>(Float(x),Float(4096-down),-Float(z)) / 4096,
                   bottom: Float(3584-down)/4096, top: Float(4608-down)/4096,
                   radius: 0.125, baseY: -Float(down)/4096)
    }
    let open = RangeFixture(distance: 2).collision
    func scene(_ bodies: [BodyVolume], wall: Int? = nil) -> CombatTrace {
        guard let wall else { return CombatTrace(bodies: bodies, collision: open) }
        let z = -Float(wall)/4096
        let edge = StreetBarrier(start: [-2,z], end: [2,z], radius: 0, height: 2)
        let map = MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: [edge],
                           foliage: nil, location: .opening, batches: [], instances: 0)
        return CombatTrace(bodies: bodies, collision: TownCollision(map: map))
    }

    // weapon_data.c 30, 40, 50. Offsets relative to 637, 584, 614.
    for (attack, first, last) in [(MeleeSweep.Attack.light,7,11),(.heavy,12,18),(.chained,5,8)] {
        func step(_ swing: inout MeleeSweep, _ offset: Int, _ trace: CombatTrace, x: Float = 0,
                  axis: SIMD3<Float> = [0,0,-1]) -> MeleeSweep.Impact? {
            let hand = SIMD3<Float>(x,1,0)
            return swing.advance(attack, offset: offset, player: .zero, hand: hand,
                                 tip: hand + axis, trace: trace)
        }
        func strike(_ trace: CombatTrace) -> MeleeSweep.Impact? {
            var swing = MeleeSweep()
            // No sweep from a hand pose outside the active window.
            #expect(step(&swing, first-1, trace, x: -1) == nil)
            let hit = step(&swing, first, trace)
            if let hit {
                #expect(hit.sample == 1)
                #expect(swing.finished)
                #expect(step(&swing, first+1, trace) == nil)
            }
            return hit
        }

        // At the last key only the first poll can hit. A miss there
        // retires the swing even when another tick repeats that key.
        let empty = scene([])
        let center = scene([body(0,3072)])
        var lastChance = MeleeSweep()
        #expect(step(&lastChance, last-1, empty) == nil)
        #expect(step(&lastChance, last, center)?.mask == 1)
        var miss = MeleeSweep()
        #expect(step(&miss, last, empty) == nil)
        #expect(miss.finished)
        #expect(step(&miss, last, center) == nil)
        #expect(step(&miss, last+1, center) == nil)
        var late = MeleeSweep()
        #expect(step(&late, last+1, center) == nil)

        // Both reach edges, lateral tangency and a corner where the
        // two squared distances truncate separately before addition.
        for (z, expected) in [(-921,409),(-920,408),(4607,-4094),(4608,-4094)] {
            let hit = try #require(strike(scene([body(0,z)])))
            #expect(hit.mask == 1)
            #expect(hit.contacts[0].point * 4096 == SIMD3<Float>(0,4096,Float(expected)))
        }
        for target in [body(0,-922), body(0,4609), body(1332,3072), body(1219,4423)] {
            #expect(strike(scene([target])) == nil)
        }
        let side = try #require(strike(scene([body(1331,3072)])))
        #expect(side.contacts[0].point * 4096 == [818,4096,-3032])
        let corner = try #require(strike(scene([body(1219,4422)])))
        #expect(corner.contacts[0].point * 4096 == [889,4096,-4029])
        let drop = attack == .heavy ? 921 : 1536
        let low = try #require(strike(scene([body(0,3072,down: drop)])))
        let expected: SIMD3<Float> = attack == .heavy ? [0,3687,-3015] : [0,3072,-3038]
        #expect(low.contacts[0].point * 4096 == expected)
        #expect(strike(scene([body(0,3072,down: drop+1)])) == nil)

        // The second point incorporates the first conversion. The
        // geometry rays end at Z 2560 and 2688, respectively.
        let pair = [body(0,3072),body(0,3200)]
        let both = try #require(strike(scene(pair)))
        #expect(both.mask == 3)
        #expect(both.contacts.map(\.index) == [0,1])
        #expect(both.contacts.map { $0.point * 4096 } == [[0,4096,-2970],[0,4608,-2969]])
        #expect(strike(scene(pair, wall: 2048)) == nil)
        #expect(strike(scene(pair, wall: 2640))?.mask == 1)
        #expect(strike(scene(pair, wall: 2800))?.mask == 3)
        // The first candidate misses the box. Its ray still moves the
        // second endpoint from (0,2560) to (450,2827) in XZ.
        let offAxis = [body(1536,2816),body(0,3072)]
        #expect(strike(scene(offAxis))?.mask == 2)
        #expect(strike(scene(offAxis, wall: 2640)) == nil)
        // Q8 tip displacement (0,106,256) gives a pitch of 768.
        var sloped = MeleeSweep()
        let downward = try #require(step(&sloped, first, scene([body(0,3200,down: 1536)]),
                                         axis: [0,-106.0/256,-1]))
        #expect(downward.contacts[0].point * 4096 == [0,2960,-2743])

        for sample in 1...4 {
            var moving = MeleeSweep()
            let x = sample * 2048 - 4096
            let trace = scene([body(x,3072)])
            #expect(step(&moving, first, trace, x: -1) == nil)
            let hit = try #require(step(&moving, first+1, trace, x: 1))
            #expect(hit.sample == sample && hit.mask == 1)
            #expect(hit.contacts[0].point * 4096 == SIMD3<Float>(Float(x),4096,-2970))
        }
        var moving = MeleeSweep()
        let staggered = scene([body(2048,3072),body(0,3072)])
        #expect(step(&moving, first, staggered, x: -1) == nil)
        let earlier = try #require(step(&moving, first+1, staggered, x: 1))
        #expect(earlier.sample == 2 && earlier.mask == 2)
        #expect(step(&moving, first+2, staggered, x: 0.5) == nil)

        var turning = MeleeSweep()
        let diagonal = scene([body(2304,2304)])
        #expect(step(&turning, first, diagonal) == nil)
        let arc = try #require(step(&turning, first+1, diagonal, axis: [1,0,0]))
        #expect(arc.sample == 2 && arc.mask == 1)
        #expect(arc.contacts[0].point * 4096 == [2099,4096,-2099])
    }
}

// ae9ba34 EUR sharedFunc_800E71E8_2_s00 isolated with main/rng.c, seed
// 1514. Positions unused. Sfx calls recorded before attenuation. Full
// speed Q12(3.6), field_114 = 4096. Timers below are Q12 seconds.
@Test func combatVoiceRequests() {
    var voice = GroanerVoice()
    var random = CombatRandom()
    func check(_ dt: Int, _ key: Int, _ motion: GroanerVoice.Motion, _ request: GroanerVoice.Request?,
               _ timer: Int, _ cues: [[Int]], health: Int = 210, prone: Bool = false) {
        var requests: [[Int]] = []
        voice.update(delta: dt, request: request, motion: motion, health: health * 4096, prone: prone,
                     key: key, speed: 14745, limit: 14745, random: &random) { cue, gain, pitch in
            requests.append([cue.rawValue, gain] + (pitch.map { [$0] } ?? []))
        }
        #expect(voice.timer == timer)
        #expect(requests == cues)
    }
    check(164, 363, .running, nil, 2425, [[1410,64]])
    check(164, 368, .running, nil, 2261, [[1413,128,34],[1413,128,34]])
    check(164, 369, .running, nil, 2097, [])
    check(164, 370, .running, nil, 1933, [])
    check(164, 375, .running, nil, 1769, [[1413,128,33]])
    check(164, 391, .running, nil, 1605, [[1413,128,38]])
    check(164, 214, .jumping, .jump, -1228, [])
    check(1227, 221, .jumping, nil, -1, [])
    // Groaner_Update skips the voice routine entirely on a frozen update.
    check(0, 222, .jumping, nil, -1, [])
    voice.firstFall = true
    check(1, 222, .jumping, .hit, 4096, [[1411,128],[1414,128]], prone: true)
    check(1, 223, .jumping, .hit, 4095, [], prone: true)
    check(4094, 94, .other, .hit, 1, [], prone: true)
    check(1, 95, .other, .hit, 4096, [[1409,128]], prone: true)
    check(4096, 96, .other, .hit, 4096, [[1414,128]], health: 0, prone: true)
    check(4096, 363, .running, nil, 2272, [[1410,64]])
    #expect(random.rand16() == 19110)

    // Start the negative timer, then enter both paw windows on its
    // expiry. The voice precedes both paws. No repeat at the same key.
    voice = GroanerVoice()
    random = CombatRandom()
    check(164, 214, .jumping, .jump, -1228, [])
    check(1228, 368, .running, nil, 8192, [[1411,128],[1413,128,34],[1413,128,34]])
    check(164, 368, .running, nil, 8028, [])
}

// ae9ba34 EUR sfx.c 14–149, Vc_StereoBalanceGet and Sd_SfxWithPitchPlay
// isolated with truncating sqrt / VectorNormal, cardinal view matrices,
// Q7 global 128 and volumeSe 127. nil pitch follows Sd_SfxPlay (fine 0).
// Check integer inputs to the mixer separately from VAB PCM and host pan.
@Test func combatMixerInputs() {
    var camera = CameraPose(position: [0,0,2], yaw: 0, pitch: 0)
    func check(_ cue: CombatSound.Sample, _ position: SIMD3<Float>, _ volume: Int, _ pitch: Int?,
               _ expected: [Int]) {
        let v = CombatSound(cue, at: position, volume: volume, pitch: pitch, player: .zero, camera: camera).mix
        #expect([v.volume, v.balance, v.left, v.right, v.fine] == expected)
    }
    check(.attack(.handgun), .zero, 128, nil, [255,0,127,127,0])
    check(.cue(.bite), .zero, 32, nil, [64,0,32,32,0])
    check(.cue(.step), [1,0,2], 128, 37, [245,127,1,94,186])
    check(.cue(.step), [-1,0,2], 128, 37, [245,-127,94,1,186])
    check(.cue(.step), [3,0,-2], 64, -7, [96,76,16,37,92])
    check(.cue(.leap), [-12,0,-3], 128, nil, [42,-119,21,2,0])
    check(.cue(.leap), [6.125,0,0], 128, nil, [126,121,4,63,0])
    check(.cue(.leap), [10,0,0], 128, nil, [64,125,1,32,0])
    check(.cue(.step), [10,3,-4], 128, 0, [52,106,4,20,127])
    camera.position.z = 12.5
    check(.cue(.leap), [10,0,0], 128, nil, [32,79,7,16,0])
    camera.yaw = .pi / 2
    check(.impact(.pipe), [0,0,-2], 192, nil, [192,-127,58,1,0])
    check(.impact(.pipe), [0,0,-64], 192, nil, [0,-127,0,0,0])
    let mono = CombatMix(source: [0,0,-2], volume: 192, pitch: nil, trim: -50, player: .zero,
                         camera: camera, mono: true)
    #expect(mono.left == 58 && mono.right == 58 && mono.balance == 0)
}

// ae9ba34 EUR game_main.c 129–135, 287–295. Synthetic horizontal
// counts in range, cap at 1052. g_DeltaTime zero freezes the controller.
// Player_Update -> Player_CombatUpdate -> Groaner_Update. For the arena
// fixture, begin the windup on update 2. Isolated EUR Anim_BlendLinear
// and Anim_PlayOnce yield 346 on update 3, 362 on 18, 214 on 21,
// then 222 on 38. Start the handgun on update 16. The locked
// raise reaches 592 on 36, then links to 594 on 38. On positive update 39 both
// actors see their incoming active keys (594 and 222).
@Test func combatUpdateOrder() {
    let a = CombatStep(vCount: 317), b = CombatStep(vCount: 634)
    let cap = CombatStep(vCount: 2048)
    #expect(a.delta == 82 && b.delta == 164 && cap.delta == 273)
    #expect(a.gravity * 4096 == 806 && b.gravity * 4096 == 1612 && cap.gravity * 4096 == 2675)

    for hz in [30,60,120] {
        var clock = SimulationClock(hz: 120)
        var f = RangeFixture(distance: 0.55)
        var frameCues: [Int] = []
        var tick = 0
        // Display cadence only groups the supplied updates. This is not
        // a measurement of the console's wall clock or its frame rate.
        for _ in 0..<(44 / (120 / hz)) {
            f.scene.clearSounds()
            for _ in 0..<clock.steps(for: 1 / Double(hz)) {
                tick += 1
                let before = f.scene.sounds.count
                if tick == 16 { f.tap(.attack) }
                let step: CombatStep = [39,41].contains(tick) ? CombatStep(vCount: 0) : tick == 42 ? b : a
                f.scene.tick(step, player: &f.player, controls: [], running: false, collision: f.collision)
                let cues = f.scene.sounds.dropFirst(before).map { $0.sample.id }
                let dog = f.scene.dogs[0]
                switch tick {
                case 1: #expect(dog.phase == .chase)
                case 2: #expect(dog.phase == .windup && dog.hasDetectedPlayer)
                case 15: #expect(f.scene.phase == .lowered)
                case 16: #expect(f.scene.phase == .raising && f.scene.upper.frame == 506)
                case 17: #expect(f.scene.upper.frame == 570)
                case 18: #expect(dog.phase == .leap && dog.sample.frame == 362)
                case 21: #expect(dog.phase == .leap && dog.sample.frame == 214)
                case 34: #expect(cues == [1411])
                case 37: #expect(dog.sample.frame == 221 && f.scene.phase == .priming)
                case 38,39:
                    #expect(dog.sample.frame == 222 && f.scene.upper.frame == 594)
                    #expect(f.scene.injury.pending == 0 && f.scene.status.rounds == 15 && cues == (tick == 38 ? [1406] : []))
                case 40,41:
                    // Damage rolls 276 and 305 bracket blood emission.
                    #expect(f.scene.status.rounds == 14 && f.scene.noise == 200)
                    #expect(dog.healthQ12 == 210 * 4096 - 439700 && dog.phase == .leap)
                    #expect(f.scene.injury.pending == 36810 && f.scene.hp == 100)
                    #expect(cues == (tick == 40 ? [1283,1286,1414] : []))
                case 42,43:
                    #expect(f.scene.injury.health == 409600 - 2 * 36810 && f.scene.injury.pending == 0)
                    #expect(f.scene.phase == .lowered && f.scene.status.rounds == 14)
                    #expect(f.scene.noise == (tick == 42 ? 32 : 16))
                    #expect(f.scene.injury.animation?.blend == (tick == 42 ? 1640 : 2460))
                    #expect(cues == (tick == 42 ? [1327] : []))
                default: break
                }
            }
            frameCues += f.scene.sounds.map { $0.sample.id }
        }
        #expect(tick == 44)
        #expect(Array(frameCues.suffix(4)) == [1283,1286,1414,1327])
    }
}

// SLES-01514. Independently enumerated VAB program/tone sample indices
// from sd_dat.c, accumulated signed samples after integer ADPCM filtering
// through the first end flag. Counts, totals and rates, no bank data.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatPCM() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    func check(_ wave: Data, _ count: Int, _ sum: Int, _ rate: Int) {
        #expect(wave.count == 44 + count * 2)
        #expect(Int(wave.u32(24)) == rate && Int(wave.u32(28)) == rate * 2)
        let total = stride(from: 44, to: wave.count, by: 2).reduce(0) { n, i in
            n + Int(Int16(bitPattern: UInt16(wave.u16(i))))
        }
        #expect(total == sum)
    }
    let cues: [(CombatCue, Int, Int, Int)] = [
        (.growl,12208,-147166,10993), (.hurt,9800,148028,10993), (.chase,3108,31017,9421),
        (.leap,11452,-193940,13103), (.step,1792,-338890,16010), (.fall,12012,-368387,11316),
        (.collapse,4844,-947,11671), (.ground,5544,497557,11671), (.breath,14000,-15088,11671),
        (.bite,2800,22028,11671), (.beak,3472,6250,11671),
        (.airCry,16968,60646,8990), (.airPain,5376,122939,8990), (.airCall,4648,-23736,8990),
        (.airAttack,7812,24809,8990), (.airDeath,6356,22636,10691), (.airHoverWing,3052,-6596,10691),
        (.airGlideWing,6356,22636,23353), (.airTransition,7812,24809,22050),
        (.concrete,1540,1983,7989), (.finish,4228,-412597,11639),
        (.grass,3556,258364,9948), (.floor4,5908,-65245,10993), (.stumble,4564,-10261,19068),
        (.floor9,3304,25602,8398), (.stumbleMetal,4508,3929,15127),
        (.floor8,4760,18656,26895), (.metal,1596,-283,8000),
        (.bugBite,3612,-10322,8990), (.bugHurt,6076,485950,8990),
        (.bugChirp,4256,43733,8990), (.bugCall,4144,76772,8990),
        (.clawStep,10276,132864,14976), (.clawGround,15092,-2288762,12586),
        (.clawHurt,12404,60199,17808), (.clawLanding,16716,-176791,16807),
        (.clawSplash,16268,-574225,15708), (.clawCall,52472,576512,16441),
        (.clawOverhead,19852,554686,16516)
    ]
    for (cue,count,sum,rate) in cues {
        let sample = try #require(assets.cues[cue])
        check(sample.wave, count, sum, rate)
    }
    let paw = try #require(assets.cues[.step])
    check(paw.wave(fine: 186), 1792, -338890, 17410)
    check(assets[.chainsaw].attack, 19096, -58368, 13458)
    check(try #require(assets[.drill].starter).wave, 15540, -4989, 14492)
    // DRILL tone 2 repeats at block 1. Its leading 28 zero samples
    // initialize the predictors but aren't part of the repeated loop.
    check(assets[.drill].attack, 5124, -2512, 13491)
    for w in [Weapon.chainsaw, .drill] {
        check(try #require(assets[w].impact), 22232, 68873, 22416)
    }
    check(assets[.blaster].attack, 30212, -2555188, 33969)
    check(assets[.handgun].attack, 9800, -218817, 15127)
    check(try #require(assets[.handgun].impact), 6776, -13145, 11897)
    check(assets[.shotgun].attack, 16688, -78133, 25452)
    check(try #require(assets[.shotgun].impact), 6776, -13145, 17991)
    // PAL SND/RIFEL.VAB sector 29350, program 0. Tones 0...3
    // reference samples 4, 1, 2 and 3. Notes 48...51 in sd_dat.c.
    check(assets[.rifle].attack, 17864, 70539, 14277)
    check(try #require(assets[.rifle].reload), 9492, 81239, 20198)
    check(try #require(assets[.rifle].empty), 7868, 30857, 20198)
    check(try #require(assets[.rifle].impact), 6776, -13145, 15127)
    check(assets[.pipe].attack, 3528, 33916, 8473)
    check(try #require(assets[.pipe].impact), 6944, -181532, 13889)
    // PAL SND/FUEL.VAB program 0, notes 48–53, tones 0–5.
    check(assets[.knife].attack, 1988, -18308, 10993)
    check(try #require(assets[.knife].impact), 7784, 703872, 14147)
    check(assets[.hammer].attack, 3528, 33916, 8473)
    check(try #require(assets[.hammer].impact), 6944, -181532, 13889)
    check(assets[.axe].attack, 4900, 978431, 11230)
    check(try #require(assets[.axe].impact), 6944, -181532, 13889)
    check(assets[.katana].attack, 8036, 147790, 13867)
    check(try #require(assets[.katana].impact), 7784, 703872, 14147)
}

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
        (257,273,[:]), (67,83,[73:2]), (120,156,[134:2,154:2]), (217,217,[217:2,222:4]),
        (273,287,[285:2,286:2]), (85,101,[92:2]), (156,186,[183:2]),
        (229,229,[229:2,230:4,233:2,234:8,235:2,236:2,237:4]),
        (51,51,[51:5,52:7,53:4]), (0,30,[:]),
        (287,300,[287:2,294:2,297:2,298:4,299:2]), (104,120,[109:2]), (188,217,[215:2]),
        (238,238,[238:2,239:2,240:2,244:2,246:4,250:2]),
        (30,43,[32:2,37:2,39:3]), (43,43,[:]), (54,54,[57:6,58:3,59:2,60:2,61:6,63:2]),
        (272,272,[272:2]), (286,286,[286:2]), (300,300,[300:2])
    ]
    let overrides = [35:82,76:155,109:286,317:216,328:242,329:243,330:244,331:245]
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
        let values = [-shape.top,-shape.floor,-shape.bottom,-shape.aim,shape.outerRadius,shape.radius,
                      shape.offset.x,shape.offset.y,shape.cylinder.x,shape.cylinder.y]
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
        let span = [21:1,22:5,23:11][index] ?? index
        let first = expand(span, keys.count)
        for (i,key) in keys.enumerated() {
            let second = i + 1 == keys.count ? spans[span-1].1 : overrides[key] ?? first[i+1]
            for t in [0,2048,4095] {
                try check(Rows.sample(motion, key: key, fraction: t), first[i], second, t)
            }
            activeCount += 1
        }
        let links: [(Int,Int,Int)]
        switch span {
        case 1,5,11:
            let source = [1:4,5:8,11:14][span]!
            let count = [1:16,5:26,11:27][span]!
            links = expand(source, count).enumerated().map { ($0.offset, $0.element, first[0]) }
        case 9:
            links = [(5,82,51),(13,100,51),(25,119,51),(100,-1,-1)]
        case 10:
            links = [(0,42,0)]
        case 17:
            links = expand(9,16).enumerated().map { ($0.offset, $0.element, 54) } + [(100,54,54)]
        default:
            let row = index == 13 ? 186 : first[0]
            links = [(0,row,row)]
        }
        for (relative,a,b) in links {
            for t in [0,2048,4095] {
                try check(Rows.link(motion, relative: relative, alpha: t), a, b, t)
            }
            linkCount += 1
        }
    }
    #expect(activeCount == 433 && linkCount == 174)
    #expect(Set(0...300).subtracting(seen) == [65,66,84,102,103,187])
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
    #expect(map.u16(0x1a346) == 0x3c02 && map.u16(0x1a352) == 0x2442) // lui / addiu v0
    #expect(map.u32(0x1a34c) == 0x92030002) // unsigned control byte at +2
    #expect(map.u32(0x1a354) == 0x00031880 && map.u32(0x1a358) == 0x00621821) // index * 4 + base
    #expect(map.u32(0x1a35c) == 0x8c620000 && map.u32(0x1a364) == 0x0040f809) // lw / jalr
    let controls: [(Groaner.Control, Int)] = [
        (.walk,0x1a380), (.run,0x1a83c), (.jump,0x1b1d8), (.circle,0x1b82c), (.recoil,0x1bef4),
        (.stunFront,0x1bf58), (.stunRight,0x1bf58), (.stunLeft,0x1bf58), (.death,0x1c2d8)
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
        dog.advance(time.next(), towards: [0,0,-distance], awake: true, canAttack: true,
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

    for (angle, control) in [(Float.pi, Groaner.Control.stunFront), (-Float.pi/2,.stunRight), (Float.pi/2,.stunLeft)] {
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
        41: [361,0,0,2,0,0,0,0],
        42: [362,0,-110,43,5034,-13140,0,0],
        47: [214,0,-619,250,5034,-11465,0,0],
        63: [217,0,-1966,910,5034,-8793,0,0],
        88: [221,0,-3358,1941,5034,-4618,0,0],
        89: [222,0,-3393,1982,5024,-4116,0,0,252,-6634,2710],
        93: [223,0,-3490,2147,4984,-2108,0,6,450,-6748,2843],
        97: [223,3,-3520,2307,4944,-100,0,30,517,-6795,2938],
        98: [223,5,-3517,2348,4934,402,0,36,534,-6796,2962],
        99: [224,7,-3510,2387,4924,904,0,42],
        137: [233,339,-140,3794,4544,19980,0,270],
        138: [233,354,0,3827,4534,0,0,276],
        139: [233,369,0,3860,4524,0,0,282],
        176: [242,1033,0,4841,3310,0,0,504],
        177: [243,1052,0,4860,3310,0,512,512],
        1042: [362,0,-120,43,5034,-14343,0,0],
        1088: [221,0,-3827,1941,5034,-5821,0,0],
        1089: [222,0,-3872,1982,5024,-5319,0,0,252,-7103,2710],
        1093: [223,0,-4010,2147,4984,-3311,0,6,450,-7258,2843],
        1098: [223,5,-4087,2348,4934,-801,0,36,534,-7356,2962],
        1099: [224,7,-4090,2387,4924,-299,0,42],
        1100: [224,9,-4089,2426,4914,203,0,48],
        1140: [233,384,-610,3893,4514,20283,0,288],
        1141: [234,400,-512,3926,4504,0,0,294],
        1142: [234,416,-512,3959,4494,0,0,300],
        1177: [243,1052,-512,4860,3310,0,512,512],
        2041: [361,0,0,2,0,0,0,0],
        2042: [362,0,-110,43,5034,-13140,0,0],
        2047: [214,0,-619,250,5034,-11465,0,0],
        2063: [217,18,-1966,900,5034,-8793,60,60],
        2088: [221,218,-3358,1893,5034,-4618,212,212],
        2089: [222,231,-3393,1931,5024,-4116,219,219,702,-6634,2541],
        2093: [223,288,-3490,2084,4984,-2108,240,246,958,-6748,2571],
        2097: [223,350,-3520,2232,4944,-100,240,270,1056,-6795,2635],
        2098: [223,367,-3517,2270,4934,402,240,276,1081,-6796,2652],
        2099: [224,383,-3510,2306,4924,904,240,282],
        2137: [233,1208,-140,3490,4544,19980,240,510],
        2138: [233,1234,0,3515,4534,0,240,516],
        2139: [233,1260,0,3540,4524,0,240,522],
        2176: [242,2240,0,4211,3310,0,240,744],
        2177: [243,2264,0,4221,3310,0,752,752],
    ]
    for route in 0...2 {
        let curb: Float = route == 1 ? 0.125 : 0
        let street = try combatStreet(curb: curb)
        var dog = Groaner(.zero, collision: street, stats: .init(healthQ12: 210*4096, speedQ12: 4096))
        var time = NativeSteps(), random = CombatRandom()
        var hits = [Int]()
        for tick in 1...177 {
            let targetX: Float = route == 2 ? Float(max(0,tick-51) * 26) / 4096 : 0
            let key = dog.playback.key
            let cylinder = rig.cylinder(dog)
            let mouth = dog.mouth(at: cylinder)
            let result = dog.advance(time.next(), towards: [targetX,curb,-1], awake: true, canAttack: true,
                                     collision: street, random: &random, cylinder: cylinder)
            if result != nil { hits.append(tick) }
            if (221...224).contains(key) {
                #expect(dog.biteSweep.finished == (key >= 222))
            }
            guard let expected = checkpoints[route * 1000 + tick] else { continue }
            let m = dog.movement
            let pos = dog.position * 4096
            let actual = [key,Int(pos.x),Int(-pos.y),Int(-pos.z),m.speed,m.fallSpeed,m.yaw,m.heading]
            #expect(actual == Array(expected.prefix(8)), "route \(route) update \(tick)")
            if expected.count > 8 {
                let origin = mouth * 4096
                #expect([Int(origin.x),Int(-origin.y),Int(-origin.z)] == Array(expected.suffix(3)))
            }
            #expect(m.airborne == (42..<(route == 1 ? 141 : 138)).contains(tick))
            if tick >= 2 { #expect(dog.attacking == (tick < 177)) }
        }
        #expect(hits == [89])
    }
}

// A 4x1 transparent indexed TIM makes synthetic collision fixtures
// independent of the player's disc. The map only reads the batch label.
func combatStreet(curb: Float = 0, walls: [StreetBarrier] = []) throws -> TownCollision {
    var tim = Data(repeating: 0, count: 66)
    tim[0] = 16
    tim[4] = 8
    tim[8] = 44
    tim[16] = 16
    tim[18] = 1
    tim[52] = 14
    tim[60] = 1
    tim[62] = 1
    func panel(_ z: Float, _ end: Float, _ y: Float) -> [MapScene.Corner] {
        let a = SIMD3<Float>(-16,y,z), b = SIMD3<Float>(16,y,z)
        let c = SIMD3<Float>(16,y,end), d = SIMD3<Float>(-16,y,end)
        return [a,b,c,a,c,d].map { .init(position: $0, uv: .zero) }
    }
    let batch = MapScene.Batch(texture: "THR0001F", atlas: try Atlas(tim),
                               corners: panel(16,-0.5,0) + panel(-0.5,-16,curb))
    return TownCollision(map: MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [],
                                       barriers: walls, foliage: nil, location: .opening, batches: [batch], instances: 0))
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
        [ // Handgun, ground
            [0,0,0,0,0,0,0,1750,1024,2,5,4,191],
            [1,0,0,0,0,0,-8,1750,1013,2,5,4,191],
            [2,0,0,0,0,0,-16,1750,1002,2,5,4,191],
            [16,0,0,0,0,0,-119,1750,848,2,5,5,20],
            [52,0,0,0,0,0,-298,1750,0,2,5,5,28],
            [53,0,0,0,0,0,-298,1750,0,0,5,5,28],
            [151,0,0,0,0,0,-298,-298,0,0,5,19,191],
        ],
        [ // Handgun, airborne
            [0,0,-1966,910,0,-8793,0,1750,1024,6,3,21,217],
            [1,0,-2038,910,0,-8626,8,0,1013,6,3,21,217],
            [2,0,-2109,910,0,-8459,8,0,1002,6,3,21,217],
            [16,0,-2957,910,0,-6121,7,0,848,6,3,21,220],
            [74,0,-140,910,0,19980,-146,270,210,6,3,21,233],
            [75,0,0,910,0,0,-147,276,199,2,3,21,233],
            [76,0,0,910,0,0,-148,282,188,2,3,21,233],
            [94,0,0,910,0,0,-155,357,0,2,3,21,238],
            [95,0,0,910,0,0,-155,357,0,0,3,21,238],
            [114,0,0,910,0,0,357,357,0,0,4,33,363],
        ],
        [ // Three shotgun pellets, ground
            [0,0,0,0,0,0,0,0,1024,2,7,14,191],
            [1,0,0,0,0,0,8,0,1013,2,7,14,191],
            [2,0,0,0,0,0,16,0,1002,2,7,14,191],
            [16,-688,0,70,0,0,119,0,848,18,7,15,135],
            [94,-4750,0,1896,0,0,358,0,0,18,7,15,155],
            [95,-4799,0,1925,0,0,358,0,0,16,7,15,155],
            [248,-5095,0,2100,0,0,358,358,0,0,7,17,165],
        ],
        [ // Three shotgun pellets, airborne
            [0,0,-1966,910,0,-8793,0,0,1024,6,7,14,217],
            [1,0,-2037,910,0,-8458,8,0,1013,6,7,14,217],
            [2,0,-2105,910,0,-8123,16,0,1002,6,7,14,217],
            [16,-688,-2766,980,0,-3433,118,0,848,22,7,15,135],
            [71,-3619,-69,2128,0,14992,343,0,243,22,7,15,149],
            [72,-3671,0,2157,0,0,345,0,232,18,7,15,150],
            [73,-3721,0,2185,0,0,346,0,221,18,7,15,150],
            [94,-4758,0,2794,0,0,356,0,0,18,7,15,155],
            [95,-4809,0,2824,0,0,356,0,0,16,7,15,155],
            [248,-5103,0,2998,0,0,356,356,0,0,7,17,165],
        ],
        [ // Pipe surprise hit, ground
            [0,0,0,0,2773,-1970,0,-1536,1024,2,7,14,191],
            [1,-16,-14,-16,2712,-1635,-8,-1536,1013,6,7,14,191],
            [2,-32,-25,-32,2712,-1300,-16,-1536,1002,6,7,14,191],
            [11,-578,-1,-214,2712,1715,-84,-1536,903,22,7,15,134],
            [12,-651,0,-238,2712,0,-91,-1536,892,18,7,15,134],
            [13,-724,0,-262,2651,0,-98,-1536,881,18,7,15,135],
            [16,-942,0,-336,2467,0,-119,-1536,848,18,7,15,135],
            [94,-5293,0,-2529,0,0,-358,-1536,0,18,7,15,155],
            [95,-5342,0,-2559,0,0,-358,-1536,0,16,7,15,155],
            [737,-5638,0,-2740,0,0,-358,-358,0,0,9,38,110],
        ],
        [ // Pipe surprise hit, airborne
            [0,0,-1966,910,2773,-10763,0,-1536,1024,6,7,14,217],
            [1,-17,-2053,893,2773,-10428,-8,-1536,1013,6,7,14,217],
            [2,-34,-2137,876,2773,-10093,-16,-1536,1002,6,7,14,217],
            [16,-960,-3028,556,2773,-5403,-118,-1536,848,22,7,15,135],
            [80,-5430,-131,-2003,2773,16037,-353,-1536,144,22,7,15,152],
            [81,-5496,0,-2050,2773,0,-354,-1536,133,18,7,15,152],
            [82,-5561,0,-2096,2712,0,-355,-1536,122,18,7,15,152],
            [111,-6806,0,-2978,939,0,-356,-1536,0,2,7,15,159],
            [112,-6811,0,-2983,878,0,-356,-1536,0,0,7,15,160],
            [737,-6841,0,-2953,0,0,-356,-356,0,0,9,38,110],
        ],
        [ // Knockdown followed by kick, ground
            [0,0,0,0,0,0,0,2048,1024,2,6,6,191],
            [1,0,0,0,0,0,0,2048,0,2,6,6,191],
            [2,6,0,0,792,0,0,1024,0,0,6,6,191],
            [16,6,0,-2147,0,0,0,0,0,16,6,7,41],
            [811,6,0,-7597,0,0,0,0,0,0,9,36,15],
        ],
        [ // Knockdown followed by kick, airborne
            [0,0,-1966,910,0,-8793,0,2048,1024,6,6,6,217],
            [1,0,-2037,910,0,-8458,0,2048,0,6,6,6,217],
            [2,7,-2105,910,853,-8123,0,1024,0,4,6,6,217],
            [16,7,-2766,-1231,0,-3433,0,0,0,20,6,7,41],
            [71,7,-69,-11221,0,14992,0,0,0,20,6,7,55],
            [72,7,0,-11407,0,0,0,0,0,16,6,7,56],
            [73,7,0,-11407,0,0,0,0,0,0,6,7,56],
            [811,7,0,-11407,0,0,0,0,0,0,9,36,15],
        ],
    ]
    for (route, rows) in traces.enumerated() {
        var time = NativeSteps(), random = CombatRandom()
        var dog = Groaner(.zero, collision: street, stats: .init(healthQ12: 210*4096, speedQ12: 4096))
        func advance() {
            dog.advance(time.next(), towards: [0,0,-1], awake: true, canAttack: true, collision: street, random: &random)
        }
        if route % 2 == 1 { for _ in 1...63 { advance() } }
        switch route / 2 {
        case 0: dog.hit(damageQ12: 100*4096, heading: 1750 * .pi / 2048)
        case 1: dog.hit(damageQ12: 3*50*4096, heading: 0)
        case 2:
            dog.hit(damageQ12: 4*70*4096, heading: 410 * .pi / 2048,
                    impulse: SIMD3<Float>(-2365,2365,2365) / 4096)
        default: dog.hit(damageQ12: 110*4096, heading: .pi)
        }
        var update = 0
        for expected in rows {
            while update < expected[0] {
                update += 1
                if route >= 6 && update == 2 {
                    dog.hit(damageQ12: 1000*4096, heading: .pi, impulse: [0.25,0,0])
                }
                advance()
            }
            let m = dog.movement
            let pos = dog.position * 4096
            let status = dog.playback.motion.rawValue * 2 + (dog.playback.linking ? 0 : 1)
            let flags = (m.reacting ? 2 : 0) | (m.airborne ? 4 : 0) | (m.sliding ? 16 : 0)
            let actual = [update,Int(pos.x),Int(-pos.y),Int(-pos.z),m.speed,m.fallSpeed,m.yaw,m.heading,
                          m.turnRate,flags,dog.control?.rawValue ?? 0,status,dog.playback.key]
            #expect(actual == expected, "route \(route) update \(update)")
        }
        #expect(dog.hp == [110,60,0,0][route / 2])
    }
}

// Groaner_ControlJumpAttack 713–721 and Combat_MeleeHitCheck 1638–1844.
// At yaw 0, the strike extends from 409 to 1638 with half-height and
// half-width 614. Harry's top is -6553 and his hit radius is 942.
@Test func combatBiteWindow() throws {
    let street = try combatStreet()
    func strike(_ sweep: inout MeleeSweep, _ key: Int, x: Int = 0, y: Int = 3276,
                z: Int = 1024, wall: TownCollision? = nil) -> MeleeSweep.Impact? {
        let mouth = SIMD3<Float>(Float(x),Float(y),0) / 4096
        return sweep.bite(key: key, mouth: mouth, yaw: 0, eye: [0,0.5,0],
                          player: [0,0,-Float(z)/4096], collision: wall ?? street)
    }
    for key in 221...224 {
        var bite = MeleeSweep()
        #expect((strike(&bite, key) != nil) == (222...223).contains(key))
        #expect(strike(&bite, key) == nil)
    }
    for d in -1...1 {
        var side = MeleeSweep(), top = MeleeSweep(), reach = MeleeSweep()
        #expect((strike(&side, 222, x: 1556+d) != nil) == (d <= 0))
        #expect((strike(&top, 222, y: 7167+d) != nil) == (d <= 0))
        #expect((strike(&reach, 222, z: 2580+d) != nil) == (d <= 0))
    }
    // A previous miss must still seed the subsequent sweep, even
    // when neither endpoint overlaps Harry. The first step grazes him.
    var moving = MeleeSweep()
    #expect(strike(&moving, 222, x: -3000) == nil)
    #expect(strike(&moving, 223, x: 3000)?.sample == 1)
    #expect(strike(&moving, 223) == nil)
    let fence = StreetBarrier(start: [-1,-0.15], end: [1,-0.15], radius: 0, height: 2)
    var blocked = MeleeSweep()
    let wall = try combatStreet(walls: [fence])
    #expect(strike(&blocked, 222, z: 2400, wall: wall) == nil)
    #expect(strike(&blocked, 223, z: 2400) != nil)

    let trace = CombatTrace(bodies: [.harry([0.25,0,0])], collision: street)
    for attack in [MeleeSweep.Attack.kick, .stomp] {
        let foot = MeleeLine(hand: [0,0.125,0], direction: [1,0,0])
        var swing = MeleeSweep()
        let contact = swing.finish(attack, offset: attack.window.lowerBound, player: .zero, line: foot, trace: trace)
        let hit = try #require(contact)
        #expect(hit.impulse == (attack == .kick ? SIMD3<Float>(0.25,0,0) : .zero))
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
        [ // Right angle
            [1,1056,876,-2757,0,32768,2,123,1558,33,363,10647,11,60],
            [2,1056,876,-2593,0,32768,2,246,3116,33,363,21776,56,175],
            [3,1056,876,-2429,0,32768,2,369,4674,33,363,5486,156,332],
            [4,1056,876,-2265,0,32768,2,492,6232,33,364,24387,326,513],
            [5,1056,876,-2101,0,32768,2,615,7790,33,364,14910,577,695],
        ],
        [ // Moving dog
            [1,1056,398,-2757,0,32768,2,123,1558,33,363,10647,11,60],
            [2,1056,398,-2593,0,32768,2,246,3116,33,363,21776,56,175],
            [3,1056,398,-2429,0,32768,2,369,4674,33,363,5486,156,332],
            [4,1056,398,-2265,0,32768,2,398,6232,33,364,24387,298,536],
            [5,1056,398,-2101,0,32768,2,398,7790,33,364,14910,476,790],
        ],
        [ // Blocked on all sides
            [1,1056,4096,-2607,0,32768,2,0,1558,33,363,27061,0,62],
            [2,1056,4096,-2443,0,32768,2,0,3116,33,363,15157,0,186],
            [3,1056,4096,-2279,0,32768,2,0,4674,33,363,7613,0,373],
        ],
        [ // Cover, shot, loss of sight and re-entry
            [1,1184,0,0,0,20480,2,0,984,32,363,19794,0,39],
            [2,1056,534,-2050,0,20480,2,123,2542,33,363,14434,18,138],
            [3,1184,534,-1886,512,20480,2,246,4100,33,363,21776,78,290],
            [4,1056,534,-1722,512,20480,2,369,5658,33,363,5486,199,480],
            [5,1184,27,-1558,1024,20480,2,246,7216,33,363,11948,305,747],
            [6,32,27,-1394,1024,20480,1,123,8774,34,363,24387,370,1091],
            [7,160,27,-1394,305,17475,1,123,7790,34,363,31955,428,1396],
            [11,160,27,-1394,305,17475,1,123,3854,34,363,20165,586,2231],
            [12,160,27,-1394,305,17475,1,123,2870,34,371,21867,607,2342],
            [17,160,27,-1394,305,17475,1,123,2048,34,371,7613,682,2742],
            [18,160,27,-1394,305,17475,1,123,2048,35,371,32198,697,2822],
            [19,1184,27,-1394,305,17475,2,123,2048,32,363,26426,712,2902],
            [20,1184,-18,-1230,305,17475,2,0,3606,33,363,15099,712,3046],
            [25,1184,-18,-410,305,17475,2,-18,11396,33,365,8658,664,4696],
        ],
        [ // Circle and return to pursuit
            [1,1184,0,0,0,4096,4,0,1558,33,363,19794,0,62],
            [2,1440,-1923,-2757,0,4096,4,-82,3116,33,363,10647,-16,185],
            [3,1440,-1923,-2593,0,24761,4,-164,4674,33,363,27215,-63,366],
            [4,1184,-1923,-2429,0,24761,2,-246,6232,33,363,26713,-155,597],
            [5,1184,4,-2265,0,24761,2,-123,7790,33,364,24660,-214,902],
            [6,1184,6,-2101,0,24761,2,0,9348,33,364,5486,-214,1276],
            [7,1184,6,-1937,0,24761,2,6,10906,33,365,18696,-210,1712],
            [8,1184,6,-1773,0,24761,2,6,12464,33,366,28748,-206,2211],
        ],
    ]
    func wall(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> StreetBarrier {
        StreetBarrier(start: a, end: b, radius: 0, height: 2)
    }
    let clear = try combatStreet()
    let corner = try combatStreet(walls: [wall([-1,-0.5],[0.4,-0.5]),wall([-1,-0.5],[-1,0.8])])
    let r: Float = 0.34375
    let box = try combatStreet(walls: [wall([-r,-r],[r,-r]),wall([r,-r],[r,r]),
                                       wall([r,r],[-r,r]),wall([-r,r],[-r,-r])])
    let time = CombatStep(vCount: 634)
    for (route, rows) in traces.enumerated() {
        let patrol = route == 3
        var dog = Groaner(.zero, collision: clear, stats: .init(healthQ12: 210*4096,speedQ12: 4096),
                          spawn: patrol ? .patrol : .practice)
        var player: SIMD3<Float> = [0,0,patrol ? -5 : route == 4 ? -1 : -8]
        var random = CombatRandom()
        if !patrol {
            dog.advance(time, towards: player, awake: true, canAttack: true, collision: clear, random: &random)
        }
        let count = try #require(rows.last?.first)
        for tick in 1...count {
            let covered = route == 0 || (patrol && (2...4).contains(tick))
            let street = covered ? corner : route == 2 ? box : clear
            if patrol {
                if (2...5).contains(tick) { player.x = Float(tick-1)/16 }
                if tick == 6 { player = dog.position - [0,0,13] }
                if tick == 7 { player.z = dog.position.z - 4 }
            }
            if route == 4 && tick == 3 { player.z = dog.position.z - 6 }
            let actors = route == 1 ? [ActorCylinder(point: [Float(tick-1)*0.3125,-0.5],
                                                     bottom: 0, top: 0.75, radius: 0.21875)] : []
            dog.advance(time, towards: player, awake: true, canAttack: route != 4, collision: street,
                        random: &random, actors: actors, noise: patrol && tick == 3 ? 200 : 0)
            guard let expected = rows.first(where: { $0[0] == tick }) else { continue }
            let nav = dog.navigation
            var probe = random
            let flags = (nav.tracksPlayer ? 32 : 0) | (nav.detecting ? 128 : 0)
                      | (nav.circling ? 256 : 0) | (nav.running ? 1024 : 0)
            let status = dog.playback.motion.rawValue * 2 + (dog.playback.linking ? 0 : 1)
            let actual = [tick,flags,nav.bearing,nav.timer,Int(nav.target.x*4096),Int(-nav.target.y*4096),
                          dog.control?.rawValue ?? 0,dog.movement.yaw,dog.movement.speed,status,dog.playback.key,
                          probe.rand16(),Int(dog.position.x*4096),Int(-dog.position.z*4096)]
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
    for distance in [383,384,385,767,768,769] {
        for lucky in [false,true] {
            var stream = lucky ? before : CombatRandom()
            var expected = stream
            let next = nav.next(distance: distance*64, angle: 0, height: 0, wall: true,
                                canAttack: true, random: &stream)
            let patrol = distance > 768 || (lucky && distance > 384)
            #expect(next == (patrol ? .patrol : nil))
            if distance <= 768 { _ = expected.rand16() }
            #expect(stream.rand16() == expected.rand16())
        }
    }
    // Jump eligibility excludes exactly Q12_ANGLE(30) or Q12(0.8).
    for angle in [-341,-340,340,341] {
        for height in [-3276,-3275,3275,3276] {
            var stream = CombatRandom()
            let next = nav.next(distance: 5504, angle: angle, height: height, wall: false,
                                canAttack: true, random: &stream)
            #expect((next == .windup) == (abs(height) < 3276 && abs(angle) < 341))
        }
    }
    // Control4 838–870. Q12 outputs before, at and after each threshold.
    for (t,p) in [(24575,0),(24576,0),(24577,1024),(30719,3327),(30720,3328),(30721,2048)] {
        #expect(GroanerNavigation.chaseChance(elapsed: t, distance: 0) == p)
    }
    for (d,p) in [(14335,0),(14336,0),(14337,1024),(21503,4159),(21504,4160),(21505,2048)] {
        #expect(GroanerNavigation.chaseChance(elapsed: 0, distance: d) == p)
    }
}

@Test func combatSightLayers() throws {
    // ray.c 467–519 and 558–585. An X edge in a single cell, from
    // (0,-512,256) to (512,-512,256). Positive Z gives nonnegative
    // NCLIP, so side 0 rejects that direction. Reversing tests side 1.
    func grid(_ a: UInt8, _ b: UInt8, material: UInt8) throws -> TownCollision {
        let h = 0x54
        var data = Data(count: h+128)
        func write(_ p: Int, _ value: Int) {
            data[h+p] = UInt8(truncatingIfNeeded: value)
            data[h+p+1] = UInt8(truncatingIfNeeded: value >> 8)
        }
        data[h+8] = 2
        data[h+9] = 1
        data[h+10] = 1
        write(12,48)
        write(16,60)
        write(20,72)
        write(28,512)
        data[h+30] = 1
        data[h+31] = 1
        write(32,84)
        write(36,1)
        write(40,92)
        write(50,-512)
        write(52,256)
        write(54,512)
        write(56,-512)
        write(58,256)
        data[h+66] = material
        data[h+79] = 1
        data[h+80] = a
        data[h+81] = b
        write(88,1)
        let g = try IPDRayGrid(data)
        return TownCollision(map: MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: [],
                                           rayGrids: [g], foliage: nil, location: .opening, batches: [], instances: 0))
    }
    for sides in 0...3 {
        for material: UInt8 in [0,1,12] {
            let street = try grid(sides & 1 == 0 ? 255 : 0, sides & 2 == 0 ? 255 : 0, material: material)
            for forward in [true,false] {
                let origin = SIMD3<Float>(1,0,forward ? -0.25 : -1.75)
                let delta = SIMD2<Float>(0,forward ? -1.5 : 1.5)
                let trace = PursuitTrace(origin: origin, collision: street, actors: [])
                let player = origin + [0,0,delta.y]
                #expect(trace.wallToPlayer(delta) == (sides & (forward ? 1 : 2) == 0))
                #expect(trace.sightBlocked(to: player, eyeHeight: 0.5) == (sides != 0 && material == 1))
            }
        }
    }
    // A knee-high rail blocks the ground probe. Sight clears it.
    // A tall wall blocks both. A closer dog hides the wall from
    // ground probes while its smaller, offset hit box misses the sight ray.
    for height: Float in [0.25,3] {
        let street = try combatStreet(walls: [StreetBarrier(start: [-2,-1], end: [2,-1], radius: 0, height: height)])
        let trace = PursuitTrace(origin: .zero, collision: street, actors: [])
        #expect(trace.wallToPlayer([0,-3]))
        #expect(trace.sightBlocked(to: [0,0,-3], eyeHeight: 0.5) == (height == 3))
        let dog = ActorCylinder(point: [0,-0.5], bottom: 0, top: 0.8, radius: 0.25,
                                inner: aimBody([0.3,0.6,-0.5]))
        let moving = PursuitTrace(origin: .zero, collision: street, actors: [dog])
        #expect(!moving.wallToPlayer([0,-3]))
        #expect(moving.sightBlocked(to: [0,0,-3], eyeHeight: 0.5) == (height == 3))
        var dormant = GroanerNavigation(tracksPlayer: false)
        dormant.sense(player: [0,0,-3], distance: 12288, angle: 0, noise: 200, eye: 0.5, trace: moving)
        #expect(dormant.detecting && dormant.target == .zero)
    }
}

// One 4 m cell. Two-sided wall at X=128, post (640,512) of radius 64
// and one grass plane at Y=-16. All IPD coordinates here are Q8.
private func contactStreet() throws -> TownCollision {
    var data = Data(count: 0x54+112)
    func words(_ start: Int, _ values: [Int]) {
        for (i,v) in values.enumerated() {
            data[0x54+start+2*i] = UInt8(truncatingIfNeeded: v)
            data[0x54+start+2*i+1] = UInt8(truncatingIfNeeded: v >> 8)
        }
    }
    words(8, [258,257,48,0,60,0,72,0,82,0,1024,257,92,0,2,1,100,0,102,0])
    words(48, [128,-512,1024,128,-512,0])
    words(60, [0,-16,0,3,0,0])
    words(72, [0,4096,1024,256,65535])
    words(82, [6,640,-384,512,64])
    words(92, [0,0,2,1,256])
    let grid = try IPDRayGrid(data)
    return TownCollision(map: MapScene(opening: nil, media: nil, cheryl: nil, cameraZones: [], barriers: grid.barriers,
                                       rayGrids: [grid], foliage: nil, location: .opening, batches: [], instances: 0))
}

// ae9ba34 EUR collision.c:534–690. Isolated func_8006A4A8 using
// s_CharaCollisionRecord, state 3, map trigger only, no ceiling triggers.
// GTE MAC12 sign-extends the high half of the negated packed word.
// Rounded host sin/atan2 and truncated sqrt replace the PS1 math calls.
// Each row applies Harry, dog 0, dog 1 in order. Units are Q12.
@Test func combatPinnedActors() throws {
    let street = try contactStreet()
    var positions: [SIMD2<Int>] = [[3328,8192],[4880,7408],[4944,8976]]
    let inputs: [SIMD3<Int>] = [[256,0,300],[-208,0,112],[-208,0,-112]]
    let expected: [[SIMD2<Int>]] = [
        [[0,0],[199,-102],[143,67]],
        [[-31,114],[-105,45],[36,-5]],
        [[8,50],[-20,-11],[-5,-28]],
        [[5,-32],[-5,-18],[11,-20]]
    ]
    func body(_ i: Int) -> ActorCylinder {
        let p = positions[i]
        return ActorCylinder(point: SIMD2<Float>(Float(p.x),-Float(p.y)) / 4096,
                             bottom: 256.0/4096, top: (256 + (i == 0 ? 6553.0 : 2944.0))/4096,
                             radius: (i == 0 ? 1228.0 : 704.0)/4096)
    }
    for row in expected {
        for i in positions.indices {
            let other = [1,2,0].filter { $0 != i }.map(body)
            let result = street.sweep(body(i), offset: inputs[i], actors: other)
            let offset = SIMD2(result.offset.x,result.offset.z)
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
    let down = ActorCylinder(point: [380.0/256,-489.0/256], bottom: 256.0/4096, top: 832.0/4096, radius: 704.0/4096)
    for (y,x,z) in [(-752,720,60),(-751,248,148),(-750,248,148)] {
        let body = ActorCylinder.harry([248.0/256,-Float(y)/4096,-2])
        let result = street.sweep(body, offset: [720,128,60], actors: [down])
        #expect(result.offset == SIMD3(x,128,z))
        #expect(result.blocked == (y >= -751))
        #expect(result.height == -256)
    }
    // Reverse the roles. The leaping dog crosses Harry's quantized
    // top (-426 Q8). Vertical overlap uses the incoming position.
    let harry = ActorCylinder.harry([316.0/256,256.0/4096,-2])
    for (y,x,z) in [(-6736,500,44),(-6735,296,-2),(-6734,296,-2)] {
        let bottom = -Float(y)/4096
        let jumper = ActorCylinder(point: [180.0/256,-483.0/256], bottom: bottom, top: bottom + 2944.0/4096,
                                   radius: 704.0/4096)
        let r = street.sweep(jumper, offset: [500,40,44], actors: [harry])
        #expect(r.offset == SIMD3(x,40,z))
        #expect(r.blocked == (y >= -6735))
        #expect(r.height == -256)
    }
    for (x,dx,dz,stepX,stepZ,height) in [(238,-820,580,-521,580,-256), (470,880,380,492,413,-256),
                                        (560,0,0,-256,0,-256), (640,0,0,0,0,-6144)] {
        let body = ActorCylinder.harry([Float(x)/256,256.0/4096,-2])
        let result = street.sweep(body, offset: [dx,0,dz], actors: [])
        #expect(result.offset == SIMD3(stepX,0,stepZ))
        #expect(result.height == height)
        #expect(result.material == (height == -256 ? 3 : 6))
    }
}

// Same C routines with the PAL THRFF03 IPD cell, cylinder 2,
// driveway slope and concrete / grass split at edge 15.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatStreetSurfaces() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let street = TownCollision(map: try Library(url: URL(fileURLWithPath: path)).map(.opening, loadStory: false))
    for z in 37119...37122 {
        let body = ActorCylinder.harry([-2427.0/256,608.0/4096,-Float(z)/256])
        let r = street.sweep(body, offset: [0,8,128], actors: [])
        #expect(r.height == -608 && r.material == (z > 37120 ? 3 : 1))
        #expect(r.offset == SIMD3(0,8,128))
        let floor = street.streetSurface([-2427*16,z*16])
        #expect(floor.height == r.height && floor.material == r.material)
    }
    let slope = street.sweep(.harry([-2060.0/256,0,-37080.0/256]), offset: [160,8,0], actors: [])
    #expect(slope.offset == SIMD3(88,8,0))
    #expect(slope.height == -352 && slope.material == 1)
    for (z,dx,dz) in [(37380,30,160),(37390,30,144),(37400,30,-16),(37410,22,-193),(37420,20,-257)] {
        let body = ActorCylinder.harry([-2427.0/256,608.0/4096,-Float(z)/256])
        let r = street.sweep(body, offset: [30,8,160], actors: [])
        #expect(r.offset == SIMD3(dx,8,dz))
        #expect(r.height == -608 && r.material == 3)
    }
}

// Isolate the fatigue clock from the digital input and movement branches.
private extension PlayerLocomotion {
    mutating func advance(_ action: Motion, delta: Int, health: Int, phase: CombatScene.Phase) {
        guard delta > 0 else { return }
        let incoming = motion
        if action == .idle && phase == .lowered && exhaustion.tired(health: health) {
            select(.exhausted)
        } else if action != .idle || motion != .exhausted || resetIdle || phase != .lowered {
            select(action)
        }
        advance(from: incoming, to: motion, delta: delta, health: health, phase: phase)
    }
}

// ae9ba34 EUR player_control.c 469–478, 4706–4718, 5155, 5715,
// 5804, 6583–6622. The isolated lower-state branches use Q12 inputs.
// Active runs get the second increment. Crossing into or out of a run
// can change the state between those writes.
@Test func combatExhaustion() {
    typealias Effort = PlayerExhaustion.Effort
    let checks: [(Int,Bool,Effort,Bool,Int,Int)] = [
        (40959,false,.running,false,1,40959),
        (40959,true,.running,false,1,40960),
        (40959,true,.running,true,1,40961),
        (143357,true,.running,true,1,143359),
        (143358,true,.running,true,1,143360),
        (143359,true,.running,true,1,143360),
        (143360,true,.running,true,164,143360),
        (143360,true,.resting,false,164,143196),
        (143360,true,.moving,false,164,143360),
        (41000,false,.resting,false,164,40672),
        (41000,false,.moving,false,164,40836),
        (327,false,.resting,false,164,0),
        (328,false,.resting,false,164,0),
        (329,false,.resting,false,164,1)
    ]
    for (timer,incoming,effort,active,delta,expected) in checks {
        var fatigue = PlayerExhaustion(timer: timer)
        fatigue.update(delta: delta, wasRunning: incoming, effort: effort, activeRun: active)
        #expect(fatigue.timer == expected)
    }
    for hp in [122879,122880,122881] {
        for initial in [40959,40960,40961] {
            var legs = PlayerLocomotion(exhaustion: PlayerExhaustion(timer: initial))
            legs.advance(.idle, delta: 164, health: hp, phase: .lowered)
            #expect(legs.status == (hp < 122880 || initial >= 40960 ? 54 : 52))
            #expect(legs.exhaustion.timer == initial - 328)
        }
    }
    // 20 * 164 per link update. Step 2 enters the active row,
    // step 3 charges the first additional 164.
    for action: PlayerLocomotion.Motion in [.run,.runLeft,.runRight] {
        var legs = PlayerLocomotion()
        for (i,timer) in [0,164,492,820,1148].enumerated() {
            legs.advance(action, delta: 164, health: 409600, phase: .lowered)
            #expect(legs.exhaustion.timer == timer)
            #expect(legs.linking == (i == 0))
        }
        legs.advance(.idle, delta: 164, health: 409600, phase: .lowered)
        #expect(legs.exhaustion.timer == 984)
        legs.advance(.idle, delta: 164, health: 409600, phase: .aiming)
        #expect(legs.exhaustion.timer == 656)
        legs.advance(.idle, delta: 164, health: 409600, phase: .reload)
        #expect(legs.exhaustion.timer == 492)
    }
}

// Same isolated branches plus Anim_BlendLinear / Anim_PlayLoop with
// bones disabled, Q12 delta 164 per positive update, starting at key 503.
// Sound checks the incoming key. A crossed recovery threshold resets
// the two models for the following control update, not the current pose.
@Test func combatRecoveryLoop() {
    func replay(_ timer: Int, _ hp: Int, through end: Int, breaths: [Int],
                expected: [[Int]]) {
        var legs = PlayerLocomotion(exhaustion: PlayerExhaustion(timer: timer))
        var heard = [Int]()
        var feet = PlayerFootsteps()
        var random = CombatRandom()
        for tick in 1...end {
            legs.advance(.idle, delta: 164, health: hp, phase: .lowered)
            if feet.advance(legs.contact, material: 1, random: &random).contains(where: { $0.cue == .breath }) { heard.append(tick) }
            if let row = expected.first(where: { $0[0] == tick }) {
                let state = [tick,legs.exhaustion.timer,legs.status,legs.key,legs.alpha,legs.keyRate,legs.time & 4095]
                #expect(state == row)
            }
            let previous = legs.sample
            legs.advance(.idle, delta: 0, health: hp, phase: .lowered)
            #expect(legs.sample == previous)
        }
        #expect(heard == breaths)
    }
    replay(40960,122880,through: 7,breaths: [],expected: [
        [1,40632,54,503,820,20480,0], [4,39648,54,503,3280,20480,0],
        [5,39320,55,543,0,20480,0], [6,38992,55,543,0,36864,1476], [7,38664,52,543,820,20480,0]
    ])
    replay(51201,122880,through: 33,breaths: [25],expected: [
        [6,49233,55,543,0,49152,1968], [7,48905,55,543,0,45056,3772],
        [24,43329,55,551,0,40960,688], [31,41033,55,553,0,40960,3976],
        [32,40705,55,554,0,36864,1356], [33,40377,52,554,820,20480,0]
    ])
    replay(143360,122880,through: 32,breaths: [12,31],expected: [
        [11,139752,55,551,0,139264,688], [12,139424,55,552,0,139264,2168],
        [13,139096,55,553,0,135168,3484], [25,135160,55,544,0,131072,2728],
        [31,133192,55,552,0,131072,1448]
    ])
    replay(0,122879,through: 27,breaths: [26],expected: [
        [6,0,55,543,0,40961,1640], [25,0,55,551,0,40961,32], [26,0,55,551,0,40961,1672]
    ])
}

@Test func combatHeavyBreath() throws {
    // A hit leaves 29 HP and no exhaustion. After the recoil link,
    // the original breath at 551 uses SfxFlag_NoDistAtten and clears noise.
    var f = RangeFixture(distance: 30)
    f.scene.injury.contact(71*2048,from: 0)
    var sounds = [CombatSound]()
    for _ in 0..<240 {
        f.advance(1)
        if let sound = f.scene.sounds.first(where: { $0.sample == .cue(.breath) }) {
            #expect(f.scene.noise == 0 && f.player.locomotion?.status == 55)
            sounds.append(sound)
        }
    }
    #expect(f.scene.hp == 29)
    #expect(f.player.locomotion?.keyRate == 11 * 4096)
    #expect(sounds.count == 1)
    let breath = try #require(sounds.first)
    #expect(breath.sample.id == 1320 && breath.gain == 64 && breath.mix.volume == 64)
    let distant = CombatSound(.cue(.breath), at: .zero, volume: 64, player: .zero,
                              camera: CameraPose(position: [0,0,30], yaw: 0, pitch: 0))
    #expect(distant.mix.volume == 64 && distant.sample.trim == -40)
}

// EUR ae9ba34, isolated Player_FootstepSfxGet, Player_FootstepSfxPlay,
// func_8007B924 and func_80071620. MAP0_S00, seed 1514, no audio output.
// Positive updates halve field_10C before each injected control frame.
// The wall type is a separate input from the floor under Harry.
@Test func combatMaterialContacts() {
    var random = CombatRandom()
    var feet = PlayerFootsteps()
    var heard = [[Int]]()
    var noise: UInt8 = 0
    var decay = [Int]()
    func play(_ motion: PlayerLocomotion.Motion, _ keys: ClosedRange<Int>, wall: Int = 0,
              floor: (Int) -> Int) {
        for k in keys {
            let frame = PlayerFootsteps.Frame(motion: motion, status: 2 * motion.rawValue + 1, key: k)
            noise >>= 1
            for event in feet.advance(frame, material: floor(k), wall: wall, random: &random) {
                noise = event.noise
                heard.append([k,event.cue.rawValue,event.pitch ?? 999,event.gain,Int(noise)])
            }
            if motion == .turnRight { decay.append(Int(noise)) }
        }
    }
    play(.turnRight,199...205) { _ in 1 }
    play(.walk,1...8) { $0 < 6 ? 1 : 3 }
    play(.walk,16...19) { _ in 6 }
    play(.wallLeft,160...168) { _ in 1 }
    play(.stumble,170...178,wall: 10) { _ in 10 }
    play(.stumbleLeft,337...349,wall: 3) { _ in 3 }
    #expect(decay == [0,242,121,60,30,241,120])
    #expect(heard == [
        [200,1311,-14,24,242],[204,1311,-15,24,241],[6,1312,4,64,20],[18,1332,1,64,17],
        [161,1311,38,128,102],[164,1311,77,128,141],[166,1311,49,128,113],
        [171,1332,61,128,125],[173,1333,999,128,64],[174,1332,62,128,126],[176,1332,63,128,127],
        [340,1314,999,128,64],[341,1312,6,64,22],[343,1312,14,64,30],[346,1312,44,128,108]
    ])
    #expect(noise == 13 && feet.runStepCount == 0)
    #expect([0,1,3,4,6,7,8,9,10,11].map { PlayerFootsteps.sound(on: $0).rawValue }
            == [1311,1311,1312,1313,1332,1311,1330,1331,1332,1332])
    for material in [1,10] {
        var other = PlayerFootsteps()
        // Crossing 173 and 174 together emits the step before the impact.
        let hit = other.advance(.init(motion: .stumble, status: 23, key: 174),
                                material: material, wall: 11-material, random: &random)
        #expect(hit.map { $0.cue } == (material == 1 ? [.concrete,.stumbleMetal] : [.metal,.stumble]))
        #expect(hit.last?.noise == 64)
    }
}

// Same source, every key of three forward loops, then
// Player_MovementStateReset and two active idle updates.
@Test func combatRunContacts() {
    var random = CombatRandom()
    var feet = PlayerFootsteps()
    var events = [[Int]]()
    for _ in 0..<3 {
        for k in 26...45 {
            let frame = PlayerFootsteps.Frame(motion: .run, status: 7, key: k)
            for event in feet.advance(frame, material: 8, random: &random) {
                #expect(event.cue == .floor8 && event.gain == 128)
                events.append([k,event.pitch ?? -1,Int(event.noise),feet.runStepCount])
            }
        }
    }
    #expect(events == [[31,39,103,1],[41,44,108,2],[31,49,113,3],[41,79,143,4],[31,50,114,5],[41,42,106,6]])
    let link = PlayerFootsteps.Frame(motion: .idle, status: 52, key: 45)
    let idle = PlayerFootsteps.Frame(motion: .idle, status: 53, key: 503)
    #expect(feet.advance(link, material: 4, random: &random).isEmpty)
    #expect(feet.runStepCount == 0)
    #expect(feet.advance(idle, material: 4, random: &random) == [.init(.floor4,24,-7,9)])
    #expect(feet.advance(idle, material: 4, random: &random).isEmpty)
}

// EUR ae9ba34 Player_LowerBodyMoveStateGet, injected Ray_GeomTraceGet
// contacts in Q12. First height and material win. The angle comparison
// is unsigned after averaging the signed normals, without wrapping again.
@Test func combatWallProbe() throws {
    var wall = PlayerWall()
    func classify(_ normal: Int, _ height: Int, _ material: Int = 10) -> PlayerWall.Obstacle {
        let a = PlayerWall.Contact(distance: 1792, height: height, material: material, normalYaw: normal)
        let b = PlayerWall.Contact(distance: 2032, height: -300, material: 1, normalYaw: normal)
        return wall.classify(a,b,y: 0,heading: 0)
    }
    for normal in [1820,1821,2048,2274,2275] {
        let valid = normal > 1820 && normal < 2275
        for height in [-5325,-5324,-5323,-1229,-1228,-1227] {
            let expected: PlayerWall.Obstacle = valid && height <= -1228 ? (height <= -5324 ? .high : .low) : .clear
            #expect(classify(normal,height) == expected)
            #expect(wall.distance == 1912 && wall.material == 10)
        }
    }
    #expect(classify(-2048,-6000,0) == .low)
    #expect(classify(-2048,-6000,12) == .low)
    #expect(classify(-2048,-6000) == .high)

    // At 0 speed the two casts start at X ±819 and Y −1638, reaching
    // Z 3072. A hit on just the right side must not replace the record.
    let half = StreetBarrier(start: [0,-0.5], end: [2,-0.5], radius: 0, height: 2)
    let partial = try combatStreet(walls: [half])
    #expect(wall.probe(at: .zero, heading: 0, speed: 0, in: partial) == .clear)
    #expect(wall.distance == 1912 && wall.material == 10)
    for (z,h,speed,expected): (Float,Float,Int,PlayerWall.Obstacle) in [
        (0.5,2,0,.high), (0.5,0.5,0,.clear), (0.5,1,0,.low), (1,2,0,.clear), (1,2,8777,.high)
    ] {
        let edge = StreetBarrier(start: [-2,-z], end: [2,-z], radius: 0, height: h)
        let street = try combatStreet(walls: [edge])
        #expect(wall.probe(at: .zero, heading: 0, speed: speed, in: street) == expected)
        if expected != .clear { #expect(wall.distance == Int(z * 4096) && wall.material == 1) }
    }
}

private func motorControls(_ mask: Int) -> Set<Control> {
    let buttons: [Control] = [.forward,.backward,.left,.right,.stepLeft,.stepRight]
    return Set(buttons.enumerated().compactMap { mask & (1 << $0.offset) != 0 ? $0.element : nil })
}

// EUR ae9ba34, player_control.c 4663–4717, 4984–4995, 5322–5357,
// 1248–1279. At delta 164, run starts at 26 on update 3 and reaches
// 30 / 41 on 7 / 16. The 10/s link takes three updates, then idle
// blends at 5/s for five. Keep this independent of display timing.
@Test func combatRunRelease() throws {
    let street = try combatStreet()
    for (lastForward, lastShift, destination) in [(6, 40, 8), (15, 15, 20), (17, 15, 20)] {
        var player = TownPlayer(collision: street)
        player.place(at: .zero, facing: 0, collision: street)
        let link = destination == 8 ? 8 : 17
        for tick in 1...40 {
            player.updateCombat(CombatStep(vCount: 634), controls: tick <= lastForward ? [.forward] : [],
                                running: tick <= lastShift, stance: .init(weapon: .blaster),
                                health: 69 * 4096, contacts: 0, actors: [], collision: street)
            let motor = try #require(player.motor)
            let legs = motor.legs
            switch tick - link {
            case -1:
                #expect(legs.status == 7 && legs.key == (destination == 8 ? 30 : 41))
            case 0:
                #expect(motor.state == .walk && legs.gaitKey == destination)
            case 1:
                #expect(motor.state == .idle && legs.changingGait)
            case 2:
                #expect(legs.status == 5 && legs.key == destination)
            case 3:
                #expect(legs.status == 52 && legs.key == destination && legs.alpha == 820)
            case 7, 8, 40 - link:
                #expect(player.speed == 0 && player.action == .idle)
                #expect(legs.status == 53 && motor.torso.status == 53)
            default: break
            }
        }
    }
}

// EUR ae9ba34. Isolated player_control.c 647–731, 2520–2689,
// 3259–3595, 4553–6317, 6568–7009 and digital Player_Controller,
// Anim_BlendLinear / PlayLoop / PlayOnce without bones. Stationary
// active idle 53 at key 503, Normal MAP0_S00, vCount 634 (164 / 1612).
// The flat collision stub passes each offset through before Y clamping.
// Host rounded sin/cos and truncated roots. Columns in native Q12 are
// update, status, key, blend, yaw, heading, requested and adjusted speed,
// XYZ, run distance, step count and SFX. No display interpolation.
@Test func combatMotorTraces() throws {
    var street = try combatStreet()
    func replay(_ keys: (Int) -> Int, _ rows: [[Int]], lines: Int = 634, line: SourceLocation = #_sourceLocation) {
        for weapon in Weapon.allCases {
            var player = TownPlayer(collision: street)
            player.place(at: .zero, facing: 0, collision: street)
            var feet = PlayerFootsteps()
            var random = CombatRandom()
            for tick in 1...(rows.last?[0] ?? 1) {
                let mask = keys(tick)
                let input = motorControls(mask)
                let grounded = player.grounded
                player.updateCombat(CombatStep(vCount: lines), controls: input, running: mask & 64 != 0,
                                    stance: .init(weapon: weapon), health: 409600, contacts: feet.runStepCount,
                                    actors: [], collision: street)
                guard let motor = player.motor else { Issue.record("Missing movement state"); return }
                if motor.skipFirstContact { feet.skipFirstContact() }
                let events = feet.advance(motor.legs.contact, material: 1, grounded: grounded, random: &random)
                if let row = rows.first(where: { $0[0] == tick }) {
                    let p = player.position
                    let actual = [tick,motor.legs.status,motor.legs.key,motor.legs.alpha,motor.yaw,motor.heading,
                                  motor.speed,GroanerMovement.q(player.speed),GroanerMovement.q(p.x),
                                  GroanerMovement.q(-p.y),GroanerMovement.q(-p.z),motor.runDistance,
                                  feet.runStepCount,events.last?.cue.rawValue ?? 0]
                    #expect(actual == row, sourceLocation: line)
                }
            }
        }
    }
    // Walk, run, walk and release.
    replay({ $0 < 6 ? 1 : ($0 <= 33 ? 65 : ($0 <= 45 ? 1 : 0)) }, [
        [1,53,503,0,0,0,0,0,0,0,0,0,0,0],
        [2,5,1,0,0,0,1975,1975,0,0,79,0,0,0],
        [3,5,1,0,0,0,1975,1975,0,0,158,0,0,0],
        [4,5,2,0,0,0,1975,1975,0,0,237,0,0,0],
        [9,5,7,0,0,0,5734,5734,0,0,1311,0,0,1311],
        [13,5,10,0,0,0,5734,5734,0,0,2227,0,0,0],
        [14,0,10,1640,0,0,5734,5734,0,0,2456,237,0,0],
        [15,0,10,3280,0,0,9438,9438,0,0,2833,619,0,0],
        [16,7,36,0,0,0,13142,13142,0,0,3359,1148,0,0],
        [17,7,37,0,0,0,16384,16384,0,0,4015,1807,0,0],
        [22,7,43,0,0,0,16384,16384,0,0,7295,5102,1,1311],
        [23,7,44,0,0,0,16384,16384,0,-141,7951,5772,1,0],
        [30,7,32,0,0,0,16384,16384,0,0,12543,10410,2,1311],
        [37,7,41,0,0,0,16384,16384,0,0,17135,15023,2,0],
        [38,0,41,1640,0,0,16384,16384,0,0,17791,0,0,0],
        [39,0,41,3280,0,0,12434,12434,0,0,18288,0,0,0],
        [40,5,20,0,0,0,8484,8484,0,0,18627,0,0,0],
        [41,5,20,0,0,0,5734,5734,0,0,18856,0,0,1311],
        [46,5,2,0,0,0,5734,5734,0,0,20001,0,0,0],
        [47,5,3,0,0,0,1784,1784,0,0,20072,0,0,0],
        [48,52,3,820,0,0,0,0,0,0,20072,0,0,0],
        [53,53,503,0,0,0,0,0,0,0,20072,0,0,1311]
    ])
    // After six steps the right leg brakes from key 43.
    replay({ $0 <= 47 ? 65 : 0 }, [
        [3,7,26,0,0,0,7408,7408,0,0,444,527,0,0],
        [10,7,34,0,0,0,15021,15021,0,-141,4469,4587,1,0],
        [42,7,32,0,0,0,16333,16333,0,0,24565,24882,5,1311],
        [50,7,42,0,0,0,16384,16384,0,0,29812,30153,6,1311],
        [51,7,43,0,0,0,16384,16384,0,0,30468,30812,6,0],
        [52,7,44,0,0,0,16384,16384,0,-141,31124,0,0,0],
        [53,19,150,0,0,0,15397,15397,0,-217,31740,0,0,0],
        [56,19,151,0,0,0,12436,12436,0,-59,33350,0,0,1311],
        [61,19,154,0,0,0,7501,7501,0,0,35244,0,0,1311],
        [64,19,156,0,0,0,4540,4540,0,0,35906,0,0,1311],
        [68,19,159,0,0,0,592,592,0,0,36236,0,0,0],
        [69,52,159,820,0,0,0,0,0,0,36236,0,0,0],
        [73,53,503,0,0,0,0,0,0,0,36236,0,0,0]
    ])
    // Sidestep left while steering left.
    replay({ $0 <= 19 ? 20 : 0 }, [
        [1,53,503,0,4024,4024,0,0,0,0,0,0,0,0],
        [2,11,70,0,3993,2969,0,0,0,0,0,0,0,0],
        [7,11,76,0,3838,2814,0,0,0,0,0,0,0,0],
        [9,11,78,0,3776,2752,3950,3950,-212,0,-109,0,0,0],
        [14,11,84,0,3621,2597,5120,5119,-1038,0,-716,0,0,1311],
        [19,11,90,0,3466,2442,1170,1170,-1560,0,-1306,0,0,0],
        [21,11,92,0,3466,2442,0,0,-1560,0,-1306,0,0,0],
        [22,11,94,0,3466,2442,0,0,-1560,0,-1306,0,0,0],
        [23,52,94,820,3466,3466,0,0,-1560,0,-1306,0,0,0],
        [28,53,503,0,3466,3466,0,0,-1560,0,-1306,0,0,1311]
    ])
    // Run right, then release between contacts.
    replay({ $0 <= 25 ? 104 : 0 }, [
        [1,53,503,0,102,102,0,0,0,0,0,64,0,0],
        [2,16,503,3280,143,1167,3704,3703,144,0,-33,225,0,0],
        [3,17,136,0,184,1208,7408,7408,428,0,-116,527,0,0],
        [8,17,140,0,389,1413,13000,12999,2662,-100,-1268,3073,1,1311],
        [16,17,146,0,717,1741,13000,12999,5281,-100,-4444,7283,2,1311],
        [25,17,140,0,1086,2110,13000,12998,5995,-135,-9010,12018,3,0],
        [26,17,141,0,1086,2110,13000,12998,5945,-106,-9528,12539,3,0],
        [34,17,147,0,1086,2110,13000,12998,5545,-106,-13672,0,0,0],
        [35,52,147,820,1086,2110,9050,9049,5510,-12,-14033,0,0,0],
        [40,53,503,0,1086,1086,0,0,5485,0,-14283,0,0,1311]
    ])
    // Retreat with reversed steering.
    replay({ $0 <= 21 ? 10 : 0 }, [
        [1,53,503,0,4024,4024,0,0,0,0,0,0,0,0],
        [2,8,503,3280,3983,1935,1975,1975,13,0,-78,0,0,0],
        [3,9,46,0,3942,1894,3950,3950,49,0,-232,0,0,0],
        [11,9,53,0,3614,1566,4710,4709,784,0,-1528,0,0,1311],
        [21,9,62,0,3204,1156,4710,4709,2415,0,-2394,0,0,0],
        [22,9,63,0,3204,1156,760,759,2444,0,-2401,0,0,0],
        [23,52,63,820,3204,3204,0,0,2444,0,-2401,0,0,0],
        [28,53,503,0,3204,3204,0,0,2444,0,-2401,0,0,1311]
    ])
    // Jump back, brake and land.
    replay({ $0 <= 3 ? 66 : 0 }, [
        [1,53,503,0,0,0,0,0,0,0,0,0,0,0],
        [4,33,240,0,0,2048,0,0,0,0,0,0,0,0],
        [5,33,240,0,0,2048,9216,9216,0,-264,-369,0,0,0],
        [8,33,241,0,0,2048,9216,9216,0,-668,-1476,0,0,0],
        [14,33,244,0,0,2048,9216,9216,0,0,-3690,0,0,0],
        [15,33,244,0,0,2048,9216,9216,0,0,-4059,0,0,1311],
        [18,33,245,0,0,2048,5266,5266,0,0,-5007,0,0,1311],
        [19,33,246,0,0,2048,1316,1316,0,0,-5059,0,0,0],
        [20,33,246,0,0,2048,0,0,0,0,-5059,0,0,0],
        [21,52,246,820,0,0,0,0,0,0,-5059,0,0,0],
        [25,53,503,0,0,0,0,0,0,0,-5059,0,0,0]
    ])
    // player_control.c 5932–5941. At dt 157, the strict window is 235,
    // so 1880 is close enough to finish the turn before the next walk key.
    replay({ $0 == 1 ? 48 : ($0 > 7 ? 1 : 0) }, [
        [9,29,213,0,1645,1645,0,0,0,0,0,0,0,0],
        [10,29,214,0,1880,1880,0,0,0,0,0,0,0,0],
        [11,29,215,0,2048,2048,5734,5734,0,0,-219,0,0,0],
        [12,5,1,0,2048,2048,5734,5734,0,0,-438,0,0,0]
    ], lines: 607)
    // Simultaneous step buttons turn right, then walk.
    replay({ $0 == 1 ? 48 : ($0 > 7 && $0 <= 16 ? 1 : 0) }, [
        [1,53,503,0,0,0,0,0,0,0,0,0,0,0],
        [2,29,206,0,0,0,0,0,0,0,0,0,0,0],
        [6,29,210,0,984,984,0,0,0,0,0,0,0,1311],
        [9,29,213,0,1722,1722,0,0,0,0,0,0,0,0],
        [10,29,214,0,1968,1968,0,0,0,0,0,0,0,0],
        [11,29,216,0,2048,2048,5734,5734,0,0,-229,0,0,0],
        [12,5,1,0,2048,2048,5734,5734,0,0,-458,0,0,0],
        [17,5,5,0,2048,2048,5734,5734,0,0,-1603,0,0,0],
        [18,5,6,0,2048,2048,1784,1784,0,0,-1674,0,0,0],
        [19,52,6,820,2048,2048,0,0,0,0,-1674,0,0,0]
    ])
    // A second tap five updates later still chooses the left turn.
    replay({ $0 == 1 ? 16 : ($0 == 6 ? 32 : 0) }, [
        [1,53,503,0,0,0,0,0,0,0,0,0,0,0],
        [5,11,73,0,0,3072,0,0,0,0,0,0,0,0],
        [6,11,74,0,0,3072,0,0,0,0,0,0,0,0],
        [7,31,219,0,0,0,0,0,0,0,0,0,0,0],
        [11,31,223,0,3112,3112,0,0,0,0,0,0,0,1311],
        [13,31,225,0,2620,2620,0,0,0,0,0,0,0,1311],
        [16,31,229,0,2048,2048,5734,5734,0,0,-229,0,0,0],
        [17,31,230,0,2048,2048,5734,5734,0,0,-458,0,0,0],
        [18,52,230,820,2048,2048,1784,1784,0,0,-529,0,0,0],
        [22,53,503,0,2048,2048,0,0,0,0,-529,0,0,0]
    ])
    // Same C functions plus Player_LowerBodyMoveStateGet. Flat floor,
    // a perpendicular wall at Z 12 m, analytic Q8 rays and a 0.25 m
    // body clearance stub matching the outline fixture.
    func wall(_ height: Float) throws -> TownCollision {
        try combatStreet(walls: [StreetBarrier(start: [-3,-12],end: [3,-12],radius: 0,height: height)])
    }
    street = try wall(2)
    // A 2 m wall triggers stumble at 73 and the impact sound at 80.
    replay({ _ in 65 }, [
        [67,7,42,0,0,0,16384,16384,0,0,40964,41428,8,1311],
        [72,7,28,0,0,0,16384,16384,0,0,44244,44723,8,0],
        [73,7,30,0,0,0,16384,16384,0,0,44900,0,0,0],
        [74,23,170,0,0,0,15068,15068,0,0,45503,0,0,0],
        [77,23,171,0,0,0,11120,11120,0,0,46995,0,0,1311],
        [79,23,173,0,0,0,588,588,0,0,47410,0,0,0],
        [80,23,173,0,0,0,0,0,0,0,47410,0,0,1314],
        [81,23,174,0,0,0,0,0,0,0,47410,0,0,0],
        [82,23,174,0,0,0,0,0,0,0,47410,0,0,1311],
        [85,23,176,0,0,0,0,0,0,0,47410,0,0,1311],
        [89,23,179,0,0,0,0,0,0,0,47410,0,0,0],
        [90,23,179,0,0,0,0,0,0,0,47410,0,0,0],
        [91,52,179,820,0,0,0,0,0,0,47410,0,0,0],
        [95,53,503,0,0,0,0,0,0,0,47410,0,0,0],
        [96,53,503,0,0,0,0,0,0,0,47410,0,0,0]
    ])
    street = try wall(1.25)
    // A 1.25 m wall selects the left stop at the same distance.
    replay({ _ in 65 }, [
        [67,7,42,0,0,0,16384,16384,0,0,40964,41428,8,1311],
        [72,7,28,0,0,0,16384,16384,0,0,44244,44723,8,0],
        [73,7,30,0,0,0,16384,16384,0,0,44900,0,0,0],
        [74,21,160,0,0,0,15397,15397,0,0,45516,0,0,0],
        [77,21,161,0,0,0,12436,12436,0,0,47126,0,0,1311],
        [80,21,163,0,0,0,9475,9475,0,0,48128,0,0,0],
        [82,21,164,0,0,0,7501,7501,0,0,48128,0,0,1311],
        [85,21,166,0,0,0,4540,4540,0,0,48128,0,0,1311],
        [88,21,168,0,0,0,1579,1579,0,0,48128,0,0,0],
        [89,21,169,0,0,0,592,592,0,0,48128,0,0,0],
        [90,52,169,820,0,0,0,0,0,0,48128,0,0,0],
        [94,53,503,0,0,0,0,0,0,0,48128,0,0,0],
        [95,53,503,0,0,0,0,0,0,0,48128,0,0,0]
    ])
}

// Same EUR lower controller, starting at an active ready key (57/579)
// with a stationary upper body. Compare turn, heading, both speeds and
// native XYZ across guns and pipe. A target lock suppresses sidestepping.
@Test func combatReadyMovement() throws {
    let street = try combatStreet()
    func replay(_ keys: (Int) -> Int, locked: Bool = false, weapons: [Weapon] = Weapon.allCases,
                _ rows: [[Int]], line: SourceLocation = #_sourceLocation) {
        for weapon in weapons {
            var player = TownPlayer(collision: street)
            player.place(at: .zero, facing: 0, collision: street)
            let stance = PlayerMotor.Stance(weapon: weapon, phase: .aiming, locked: locked)
            for tick in 1...(rows.last?[0] ?? 1) {
                let mask = keys(tick)
                let input = motorControls(mask)
                player.updateCombat(CombatStep(vCount: 634), controls: input, running: false, stance: stance,
                                    health: 409600, contacts: 0, actors: [], collision: street)
                guard let motor = player.motor else { Issue.record("Missing movement state"); return }
                if let row = rows.first(where: { $0[0] == tick }) {
                    let p = player.position
                    let actual = [tick,motor.yaw,motor.heading,motor.speed,GroanerMovement.q(player.speed),
                                  GroanerMovement.q(p.x),GroanerMovement.q(-p.y),GroanerMovement.q(-p.z)]
                    #expect(actual == row, sourceLocation: line)
                }
            }
        }
    }
    replay({ $0 <= 8 ? 1 : 0 }, [
        [1,0,0,0,0,0,0,0],
        [2,0,0,1975,1975,0,0,79],
        [8,0,0,5734,5734,0,0,1082],
        [13,0,0,5734,5734,0,0,2227],
        [14,0,0,5734,5734,0,0,2456],
        [15,0,0,3759,3759,0,0,2606],
        [16,0,0,1784,1784,0,0,2677],
        [17,0,0,0,0,0,0,2677]
    ])
    replay({ $0 <= 8 ? 2 : 0 }, [
        [1,0,0,0,0,0,0,0],
        [2,0,2048,1975,1975,0,0,-79],
        [8,0,2048,4710,4710,0,0,-1177],
        [14,0,2048,4710,4710,0,0,-2305],
        [15,0,2048,4710,4710,0,0,-2493]
    ])
    replay({ $0 <= 13 ? 32 : 0 }, [
        [1,0,0,0,0,0,0,0],
        [2,0,1024,0,0,0,0,0],
        [8,0,1024,1975,1975,79,0,0],
        [13,0,1024,5120,5120,1057,0,0],
        [14,0,1024,5120,5120,1262,0,0],
        [21,0,1024,0,0,2048,0,0],
        [22,0,1024,0,0,2048,0,0],
        [23,0,0,0,0,2048,0,0],
        [24,0,0,0,0,2048,0,0]
    ])
    replay({ $0 <= 4 ? 32 : 2 }, locked: true, [
        [1,0,0,0,0,0,0,0],
        [4,0,0,0,0,0,0,0],
        [5,0,0,0,0,0,0,0],
        [6,0,2048,1975,1975,0,0,-79],
        [8,0,2048,4710,4710,0,0,-425],
        [12,0,2048,4710,4710,0,0,-1177]
    ])
    replay({ $0 <= 3 ? 8 : ($0 <= 7 ? 4 : 0) }, weapons: [.handgun,.shotgun], [
        [1,71,71,-2022,-2022,-9,0,-81],
        [2,142,142,-2022,-2022,-27,0,-161],
        [3,213,213,-2022,-2022,-54,0,-238],
        [4,141,141,2021,2020,-37,0,-160],
        [6,4093,4093,2021,2021,-30,0,-1],
        [7,4021,4021,2021,2020,-40,0,78],
        [8,4021,4021,46,45,-41,0,78],
        [9,4021,4021,0,0,-41,0,78]
    ])
    replay({ $0 <= 3 ? 8 : ($0 <= 7 ? 4 : 0) }, weapons: [.pipe], [
        [1,71,71,3137,3136,13,0,124],
        [2,142,142,3137,3135,40,0,246],
        [3,213,213,3137,3136,80,0,364],
        [4,141,141,-3137,-3138,52,0,240],
        [6,4093,4093,-3137,-3137,38,0,-12],
        [7,4021,4021,-3137,-3137,52,0,-138],
        [8,4021,4021,0,0,52,0,-138],
        [9,4021,4021,0,0,52,0,-138]
    ])
}

// Isolated Player_PositionUpdate with the same input clock and a
// 608 Q12 curb at Z 0.5 m. Hit on update 13 walking or 6 running.
// The rising curb clamps immediately, the drop integrates gravity.
@Test func combatMotorTerrain() throws {
    let time = CombatStep(vCount: 634)
    for armed in [false,true] {
        for weapon in Weapon.allCases {
            for sign in [-1,1] {
                for run in [false,true] where !armed || !run {
                    let street = try combatStreet(curb: Float(-sign * 608) / 4096)
                    var player = TownPlayer(collision: street)
                    player.place(at: .zero, facing: 0, collision: street)
                    let start = run ? 5 : 12
                    let height = sign == 1 ? [0,64,193,386,608] : [0,-608,-608,-608,-608]
                    let z = run ? [1481,2075,2671,3269,3868] : [1998,2227,2456,2685,2914]
                    let stance = PlayerMotor.Stance(weapon: weapon, phase: armed ? .aiming : .lowered)
                    for i in 1...(start+4) {
                        player.updateCombat(time, controls: [.forward], running: run, stance: stance,
                                            health: 409600, contacts: 0, actors: [], collision: street)
                        if i < start { continue }
                        #expect(GroanerMovement.q(-player.position.y) == height[i-start])
                        #expect(GroanerMovement.q(-player.position.z) == z[i-start])
                        #expect(player.grounded == (i == start || i == start + 4 || sign == -1))
                    }
                }
            }
        }
    }

    // Slope changes velocity, never the controller's requested speed.
    let street = try combatStreet()
    for run in [false,true] {
        var motor = PlayerMotor()
        let grade = run ? SIMD2(0,2048) : SIMD2(1024,-4096)
        for i in 1...9 {
            motor.update(time, controls: run ? [.forward] : [.forward,.right], running: run, stance: .init(),
                         position: .zero, facing: motor.yaw, grounded: true, health: 409600, contacts: 0, collision: street)
            if i == (run ? 5 : 6) { #expect(motor.adjustedSpeed(slope: grade) == (run ? 12644 : 3647)) }
        }
        #expect(motor.speed == (run ? 14980 : 5734))
        #expect(motor.adjustedSpeed(slope: grade) == (run ? 12783 : 4263))
    }
}

// A raised weapon prevents the run. The same 4 m/s zone limit must
// never promote a walk into a stumble just because a wall is near.
@Test func combatShortApproach() throws {
    let time = CombatStep(vCount: 634)
    for h: Float in [1,2] {
        let wall = StreetBarrier(start: [-3,-3], end: [3,-3], radius: 0, height: h)
        let street = try combatStreet(walls: [wall])
        for weapon in Weapon.allCases {
            for armed in [false,true] {
                var player = TownPlayer(collision: street)
                player.place(at: .zero, facing: 0, collision: street)
                let stance = PlayerMotor.Stance(weapon: weapon, phase: armed ? .aiming : .lowered)
                for tick in 1...72 {
                    player.updateCombat(time, controls: [.forward], running: true, stance: stance,
                                        health: 409600, contacts: 0, actors: [], collision: street)
                    let motor = try #require(player.motor)
                    if tick == 1 { #expect(motor.state == (armed ? .walk : .run)) }
                    #expect(player.action != .wallStop)
                    if armed { #expect(motor.state == .walk && motor.speed <= 5734) }
                }
                #expect(player.motor?.state == .walk && player.position.z == -2.75)
            }
        }
    }
}

// EUR ae9ba34f, func_8007D090 in isolation. Bone writes stubbed, match
// mode off. field_100 is the incoming poll counter, angles in 1/4096 turn.
@Test func combatFlexRate() {
    let raises = [[0,0,30,66,105,152,200,252,315,376,450,520,594,640,640,640],
                  [0,0,0,-38,-80,-126,-180,-235,-300,-364,-432,-513,-590,-640,-640,-640]]
    let turns = [[298,273,246,217,186,218,112,74,34,-8,-52,-109,-158,-209,-262,-317,-390],
                 [-298,-266,-232,-196,-158,-198,-70,-25,22,71,132,186,242,300,360,437,502]]
    let immediate = [[31,66,105,152,200,258,315], [38,80,129,180,235,300,364]]
    for (i, gun) in [Weapon.handgun, .shotgun].enumerated() {
        let sign = i == 0 ? 1 : -1
        for (n, expected) in raises[i].enumerated() {
            let pair = PlayerFlex.rotation(gun, x: sign*811, y: sign*785, poll: n, from: 0, immediate: false, delta: 162)
            #expect(pair.0 == expected && pair.1 == max(-384, min(384, expected)))
        }
        for (n, expected) in turns[i].enumerated() {
            let pair = PlayerFlex.rotation(gun, x: -sign*790, y: -sign*780, poll: n, from: sign*298,
                                           immediate: true, delta: n == 5 ? 90 : 163)
            #expect(pair.0 == expected && pair.1 == -sign*384)
        }
        for (n, expected) in immediate[i].enumerated() {
            let pair = PlayerFlex.rotation(gun, x: 607, y: 401, poll: n, from: 0, immediate: true, delta: 163)
            #expect(pair.0 == expected && pair.1 == expected)
        }

        // A manual turn snapshots the previous pitch. The active end key
        // clears the counter. Freeze and the first tail poll are distinct.
        var flex = PlayerFlex()
        flex.aim(weapon: gun, phase: .locked, inclination: 1024 + sign*298,
                 direction: 12, body: 3980, aligned: true, delta: 162)
        #expect(flex.pitch == sign*298 && flex.yaw == 128)
        flex.changeTarget()
        for (n, value) in turns[i].enumerated().dropFirst() {
            flex.aim(weapon: gun, phase: .switching, inclination: 1024 - sign*790,
                     direction: 1024 - sign*780, body: 1024, aligned: true, delta: n == 5 ? 90 : 163)
            #expect(flex.pitch == value && flex.yaw == -sign*384)
        }
        flex.aim(weapon: gun, phase: .locked, inclination: 995, direction: 2048, body: 0, aligned: true, delta: 162)
        #expect(flex.pitch == -29 && flex.yaw == 384)
        flex.aim(weapon: gun, phase: .locked, inclination: 1053, direction: 0, body: 2048, aligned: true, delta: 162)
        flex.lower(delta: 0)
        #expect(flex.pitch == 29 && flex.yaw == -384)
        for expected in [-371,-358,-345,-332,-319,-306] {
            flex.lower(delta: 75)
            #expect(flex.pitch == 0 && flex.yaw == expected)
        }
    }
}

// ae9ba34f EUR. Independent byte sampler of HB_BASE and HB_WEP4/52.
// Anim_BonesUpdate, libkmath.s 66–189 and 404–511 (GTE shifts, original
// sine table), Bone_ExtraRotationSet and Vw_MultiplyAndTransformMatrix.
// Rows hold bank, pitch, yaw, then Q8 origins of 1,4,8,10 and flash.
// No screen projection, idle smoothing, or floating transform tolerance.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatFlexBones() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let lower = PoseSample(frame: 24, next: 25, fraction: 0.75)
    let upper = PoseSample(frame: 591, next: 592, fraction: 0.5)
    let position = SIMD3<Float>(-22031,19,-638777) / 4096
    let rows = [
        [4,-640,-384, -1379, -281, 39926, -1361, -360, 39969, -1342, -367, 39894, -1325, -304, 39963, -1292, -265, 40009],
        [4,-1,0, -1379, -281, 39926, -1377, -368, 39959, -1406, -369, 39887, -1323, -360, 39932, -1259, -373, 39955],
        [4,0,0, -1379, -281, 39926, -1377, -368, 39959, -1406, -369, 39887, -1323, -360, 39932, -1259, -373, 39955],
        [4,1,0, -1379, -281, 39926, -1377, -368, 39959, -1406, -369, 39887, -1323, -360, 39932, -1259, -373, 39955],
        [4,640,384, -1379, -281, 39926, -1380, -358, 39977, -1446, -354, 39936, -1360, -396, 39944, -1311, -444, 39953],
        [52,640,-384, -1379, -281, 39926, -1436, -350, 39952, -1424, -355, 39876, -1403, -392, 39962, -1391, -456, 40046],
        [52,-640,384, -1379, -281, 39926, -1336, -362, 39913, -1398, -359, 39866, -1324, -302, 39885, -1238, -241, 39878],
        [52,-25,384, -1379, -281, 39926, -1358, -370, 39944, -1422, -367, 39899, -1327, -357, 39892, -1225, -367, 39865],
        [52,22,384, -1379, -281, 39926, -1361, -369, 39946, -1424, -367, 39902, -1329, -361, 39894, -1228, -377, 39868],
    ]
    for row in rows {
        let weapon: Weapon = row[0] == 4 ? .handgun : .shotgun
        let arm = assets[weapon]
        var origins = [Int]()
        var axes = [SIMD3<Int>]()
        for index in [1,4,8,10] {
            let bone = assets.hero.motion.combatBone(index, bank: arm.bank, lower: lower, upper: upper,
                                                      position: position, heading: 731, pitch: row[1], yaw: row[2])
            origins += [bone.offset.x,bone.offset.y,bone.offset.z]
            if index != 10 { axes += [bone.x,bone.y,bone.z] }
        }
        if row[1] == -25 {
            #expect(axes == [[-3301,491,2315],[523,4035,-128],[-2321,201,-3324],
                             [-2102,-2198,2563],[2280,1354,2998],[-2528,3031,578],
                             [130,-2738,2921],[-2328,2335,2284],[-3260,-1788,-1478]])
        }
        let anchors = arm.anchors(hero: assets.hero, locomotion: lower, upper: upper,
                                  position: position, heading: 731 * .pi / 2048,
                                  pitch: Float(row[1]) * .pi / 2048, yaw: Float(row[2]) * .pi / 2048)
        #expect(anchors.hand * 256 == SIMD3<Float>(Float(row[12]),-Float(row[13]),-Float(row[14])))
        let v = anchors.tip * 256
        origins += [Int(v.x),Int(-v.y),Int(-v.z)]
        #expect(origins == Array(row.dropFirst(3)))
    }
}

// ae9ba34f EUR. Isolated lower, upper and combat-state updates, followed
// by the two masked animation calls with vCount 625 (162 Q12), starting
// at stable 503. Flat surface, aligned retained lock or empty search,
// no wall or finisher, injected buttons. At tick 14 the reload fixtures
// replace the magazine with an empty one and a spare. Rows are tick,
// lower and upper (status, key, time fraction or link alpha), then hand
// XYZ in native Q8 from the independent PAL byte sampler in combatFlexBones.
// Grip comparisons use zero root, yaw and flex to isolate track selection.
private func weaponPoseChecks(_ assets: CombatAssets? = nil) throws {
    enum Route { case locked, pipe, reload, walk, gait, turn }
    func check(_ route: Route, _ weapon: Weapon, _ rows: [[Int]]) throws {
        let locked = route == .locked || (route == .walk && weapon != .pipe)
        var f = RangeFixture(distance: locked ? 6 : 25, second: [-5.5,-120])
        f.tap(.select(weapon))
        if route != .gait && route != .turn { f.scene.key(.aim, down: true) }
        let step = CombatStep(vCount: 625)
        for t in 1...rows.last![0] {
            var controls: Set<Control> = []
            switch route {
            case .locked:
                if t == 13 { f.tap(.attack) }
                if t == 29 { f.scene.key(.aim, down: false) }
            case .pipe: if t == 13 { f.scene.key(.aim, down: false) }
            case .reload:
                if t == 14 {
                    f.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [
                        weapon: .init(loaded: 0, reserve: 1)
                    ])
                    f.tap(.attack)
                }
            case .walk: if (5...16).contains(t) { controls = [.forward] }
            case .turn: if t <= 11 { controls = [.right] }
            case .gait: controls = [.forward]
            }
            f.scene.clearSounds()
            f.scene.tick(step, player: &f.player, controls: controls, running: route == .gait && t > 7,
                         collision: f.collision)
            guard let row = rows.first(where: { $0[0] == t }) else { continue }
            let motor = try #require(f.player.motor)
            let lower = motor.legs.sample
            let upper = f.scene.torsoPose ?? lower
            let status = f.scene.track?.status ?? motor.torso.status
            let cursors = [t, motor.legs.status, lower.frame, Int(lower.fraction * 4096),
                           status, upper.frame, Int(upper.fraction * 4096)]
            #expect(cursors == Array(row.prefix(7)), "\(route) \(weapon) tick \(t)")
            guard let assets else { continue }
            let arm = assets[weapon]
            let points = arm.anchors(hero: assets.hero, locomotion: lower, upper: upper,
                                     position: .zero, heading: 0, pitch: 0, yaw: 0)
            let hand = points.hand * 256
            #expect([Int(hand.x),Int(-hand.y),Int(-hand.z)] == Array(row.suffix(3)), "\(route) \(weapon) tick \(t)")
            let running = f.player.action == .run
            let mesh = arm.vertices(hero: assets.hero, locomotion: lower, from: nil, blend: 1,
                                    upper: f.scene.torsoPose, weight: 1, pitch: 0, running: running)
            let visible = assets.hero.hands.compactMap { id, range in
                mesh.hero[range].contains { $0 != .zero } ? id : nil
            }.sorted()
            // Player_AnimUpdate Switch0/1 and WorldGfx_HarryMeshSwap.
            let right = weapon == .rifle ? 22 : (weapon.isMelee ? 20 : 21)
            #expect(visible == [route == .gait && t >= 14 ? 18 : 17, right])
            if weapon == .rifle && route == .locked {
                // env_effects.c 2140, 2323. Joint 10, local (-2,-35,221).
                let tips: [Int: SIMD3<Float>] = [2: [69,46,-55], 14: [28,315,-158],
                    15: [47,331,-137], 28: [28,318,-155], 38: [36,107,-172]]
                if let expected = tips[t] { #expect(arm.tip == SIMD3<Int>(-2,-35,221) && points.tip * 256 == expected) }
            }
        }
    }
    try check(.locked, .rifle, [
        [1,53,503,1620,53,503,1620,60,-254,-2],
        [2,65,588,0,65,588,0,59,-253,-2],
        [12,65,597,0,65,597,0,30,-280,-55],
        [13,65,597,0,65,597,0,30,-280,-55],
        [14,61,598,0,61,598,0,30,-280,-55],
        [15,61,598,2592,61,598,2592,42,-286,-66],
        [28,61,606,3520,61,606,3520,30,-281,-57],
        [29,61,607,0,61,607,0,30,-280,-55],
        [30,61,607,0,61,607,0,30,-280,-55],
        [31,61,607,0,61,607,0,30,-280,-55],
        [32,67,597,0,67,597,0,30,-280,-55],
        [38,67,589,3608,67,589,3608,62,-260,25],
        [39,67,588,2844,67,588,2844,62,-256,18],
        [40,67,588,0,67,588,0,59,-253,-2],
        [41,52,588,810,52,588,810,60,-253,-1],
    ])
    try check(.reload, .rifle, [
        [1,53,503,1620,53,503,1620,60,-254,-2],
        [2,59,588,0,59,588,0,59,-253,-2],
        [12,59,597,0,59,597,0,30,-280,-55],
        [13,59,597,0,59,597,0,30,-280,-55],
        [14,59,597,0,59,597,0,30,-280,-55],
        [15,63,608,0,63,608,0,30,-280,-55],
        [45,63,631,2992,63,631,2992,25,-277,-64],
        [46,63,632,2136,63,632,2136,24,-277,-64],
        [47,63,633,1280,63,633,1280,24,-276,-66],
        [57,63,641,912,63,641,912,26,-283,-55],
        [58,63,642,0,63,642,0,30,-280,-55],
        [59,63,642,0,57,587,0,30,-280,-55],
        [60,63,642,0,57,587,0,30,-280,-55],
    ])
    for weapon in [Weapon.handgun] {
        try check(.locked, weapon, [
            [1, 53,503,1620, 53,503,1620, 60,-254,-2],
            [2, 65,570,0, 65,570,0, 28,-273,-8],
            [11, 65,591,1464, 65,591,1464, 8,-358,50],
            [12, 65,592,0, 65,592,0, 7,-362,50],
            [13, 65,592,0, 65,592,0, 7,-362,50],
            [14, 61,594,0, 61,594,0, 2,-346,51],
            [15, 61,594,4050, 61,594,4050, 3,-347,45],
            [25, 61,604,0, 61,604,0, 7,-362,50],
            [26, 61,604,0, 61,604,0, 7,-362,50],
            [29, 61,604,0, 61,604,0, 7,-362,50],
            [30, 67,579,0, 67,579,0, 11,-352,46],
            [31, 67,577,2522, 67,577,2522, 9,-346,46],
            [36, 67,570,2844, 67,570,2844, 23,-278,-12],
            [37, 67,570,0, 67,570,0, 28,-273,-8],
            [38, 52,570,810, 52,570,810, 33,-271,-10],
        ])
    }
    for weapon in [Weapon.shotgun] {
        try check(.locked, weapon, [
            [11, 65,591,1464, 65,591,1464, 8,-358,50],
            [12, 65,592,0, 65,592,0, 7,-362,50],
            [14, 61,594,0, 61,594,0, 2,-346,51],
            [15, 61,594,3564, 61,594,3564, 2,-346,46],
            [26, 61,604,0, 61,604,0, 7,-362,50],
            [27, 61,604,0, 61,604,0, 7,-362,50],
            [30, 67,579,0, 67,579,0, 11,-352,46],
            [31, 67,577,1712, 67,577,1712, 10,-345,46],
            [35, 67,571,368, 67,571,368, 21,-281,-13],
            [36, 67,570,0, 67,570,0, 28,-273,-8],
            [37, 67,570,0, 67,570,0, 28,-273,-8],
        ])
    }
    for weapon in [Weapon.pipe] {
        try check(.pipe, weapon, [
            [2, 57,568,0, 57,568,0, 60,-254,-2],
            [8, 57,578,2780, 57,578,2780, -6,-237,44],
            [9, 57,579,0, 57,579,0, -6,-236,45],
            [10, 57,579,0, 57,579,0, -6,-236,45],
            [13, 57,579,0, 57,579,0, -6,-236,45],
            [14, 65,579,0, 65,579,0, -6,-236,45],
            [15, 65,577,1712, 65,577,1712, -4,-240,46],
            [20, 65,569,2080, 65,569,2080, 57,-250,24],
        ])
    }
    for weapon in [Weapon.handgun] {
        try check(.reload, weapon, [
            [14, 57,579,0, 57,579,0, 11,-352,46],
            [15, 63,605,0, 63,605,0, 7,-362,50],
            [47, 63,642,3968, 63,642,3968, 6,-343,52],
            [59, 63,657,848, 63,657,848, 14,-349,47],
            [60, 63,658,0, 63,658,0, 11,-352,46],
            [61, 63,658,0, 57,579,0, 11,-352,46],
            [62, 63,658,0, 57,579,0, 11,-352,46],
        ])
    }
    for weapon in [Weapon.shotgun] {
        try check(.reload, weapon, [
            [15, 63,605,0, 63,605,0, 7,-362,50],
            [50, 63,628,2182, 63,628,2182, 22,-303,15],
            [68, 63,640,2602, 63,640,2602, 11,-349,43],
            [69, 63,641,0, 63,641,0, 11,-352,46],
            [70, 63,641,0, 57,579,0, 11,-352,46],
            [71, 63,641,0, 57,579,0, 11,-352,46],
        ])
    }
    for weapon in [Weapon.handgun] {
        try check(.walk, weapon, [
            [5, 65,577,488, 65,577,488, 11,-344,46],
            [6, 5,1,0, 65,579,2016, 15,-352,50],
            [9, 5,3,2500, 65,586,2504, 23,-339,51],
            [12, 5,6,904, 65,592,0, 15,-350,54],
            [18, 5,11,1808, 65,592,0, 23,-362,54],
            [19, 57,570,0, 65,592,0, 3,-366,50],
            [20, 57,571,1574, 65,592,0, -1,-366,44],
            [26, 57,579,0, 65,592,0, 7,-362,50],
        ])
    }
    for weapon in [Weapon.shotgun] {
        try check(.walk, weapon, [
            [5, 65,577,488, 65,577,488, 11,-344,46],
            [6, 5,1,0, 65,579,2016, 15,-352,50],
            [12, 5,6,904, 65,592,0, 15,-350,54],
            [19, 57,570,0, 65,592,0, 3,-366,50],
            [20, 57,571,2384, 65,592,0, -1,-366,43],
            [25, 57,579,0, 65,592,0, 7,-362,50],
        ])
    }
    for weapon in [Weapon.pipe] {
        try check(.walk, weapon, [
            [9, 57,579,0, 57,579,0, -6,-236,45],
            [10, 57,579,0, 57,579,0, -6,-236,45],
            [11, 5,1,0, 57,579,0, -6,-256,77],
            [12, 5,1,3564, 57,579,0, -6,-256,77],
            [18, 5,7,372, 57,579,0, -2,-245,77],
        ])
    }
    for weapon in Weapon.allCases {
        try check(.gait, weapon, [
            [1, 53,503,1620, 53,503,1620, 60,-254,-2],
            [2, 5,1,0, 5,1,0, 51,-251,2],
            [13, 5,10,2340, 5,10,2340, 62,-253,-6],
            [14, 0,10,1620, 0,10,1620, 58,-247,20],
            [15, 0,10,3240, 0,10,3240, 50,-237,46],
            [16, 7,36,0, 7,36,0, 47,-231,60],
            [17, 7,37,764, 7,37,764, 46,-243,71],
        ])
    }
    for weapon in Weapon.allCases {
        try check(.turn, weapon, [
            [1, 27,193,0, 53,503,1620, 60,-250,-2],
            [2, 27,193,2430, 27,193,0, 48,-252,-19],
            [11, 27,198,3820, 27,198,1390, 48,-252,-19],
            [12, 52,198,810, 27,198,3820, 48,-253,-19],
            [13, 52,198,1620, 52,198,810, 50,-254,-17],
            [17, 53,503,0, 52,198,4050, 60,-254,-2],
            [18, 53,503,1620, 53,503,0, 60,-254,-2],
            [19, 53,503,3240, 53,503,1620, 60,-254,-2],
        ])
    }
}

@Test func combatWeaponPose() throws {
    try weaponPoseChecks()
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatWeaponGrip() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    try weaponPoseChecks(CombatAssets(Library(url: URL(fileURLWithPath: path))))
}

// ae9ba34 EUR player_control.c 3031–3092, 8038–8047, combat.c 592–620,
// 1218–1238, 1523, 1739–1746 and ray.c 629/683. Geometry leaves the
// character null and the pipe rejects an obstructed target before HitApply.
// Only the attack sound and (for firearms) the muzzle particles survive.
// A centred free ray goes +Z in the host convention. Native 120 Hz.
@Test func combatStreetImpacts() {
    enum Surface: CaseIterable { case wall, post, miss }
    for (weapon, tick, sound, smoke) in [(Weapon.handgun,96,1283,3), (.shotgun,100,1287,5), (.rifle,51,1290,3), (.pipe,79,1294,0)] {
        for surface in Surface.allCases {
            let near = weapon == .pipe && surface != .miss
            let distance: Float = near ? 1 : 25
            let z = -146 - distance + (near ? 0.5 : 1)
            let barriers: [StreetBarrier] = switch surface {
            case .wall: [StreetBarrier(start: [-10,z], end: [-3,z], radius: 0.02, height: 2)]
            case .post: [StreetBarrier(start: [-5.5,z], end: [-5.5,z], radius: near ? 0.09 : 0.32, height: 2)]
            case .miss: []
            }
            var f = RangeFixture(distance: distance, barriers: barriers)
            let trace = CombatTrace(bodies: [], collision: f.collision)
            let contact = trace.contact(from: f.player.position + [0,0.8,0], along: [0,0,weapon == .rifle ? 15 : 12])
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
                #expect(!f.scene.status.hit)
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
private struct BloodFixture {
    var effects = CombatEffects()
    var random = CombatRandom()
    var camera = particleCamera
    static let step = CombatStep(vCount: 625)

    mutating func hit(_ x: Int = 0, _ z: Int = 0, surface: (SIMD2<Int>) -> BloodSurface = pavement) {
        effects.hit(at: [Float(x),1,-Float(z)], size: 2, owner: 0, anchor: .zero, camera: camera,
                    surface: surface, random: &random)
    }

    mutating func step(_ ticks: Int = 1, rain: Bool = false,
                       surface: (SIMD2<Int>) -> BloodSurface = pavement) {
        for _ in 0..<ticks {
            effects.advance(Self.step, camera: camera, rain: rain, surface: surface, random: &random) { _ in .zero }
        }
    }
}

// ae9ba34 EUR combat.c 1433–1523 and env_effects.c 678–762,
// 934,1073,1362,1769. Each particle retains the CLUT of its own hit.
@Test func combatBloodPalette() throws {
    let sources: [BloodSource] = [.harry, .air, .groaner, .scratcher]
    #expect(sources.map(\.rawValue) == [1,2,6,8])
    var f = BloodFixture()
    for (i, source) in sources.enumerated() {
        f.effects.hit(at: [Float(i),1,0], size: 2, owner: i-1, blood: source, anchor: .zero,
                      camera: f.camera, surface: pavement, random: &f.random)
    }
    f.step()
    #expect(f.effects.sprites.map { $0.tile.palette } == [0,0,0,0,0,0,6,6])
    #expect(f.effects.sprites.last?.tile.pageOrigin == SIMD2(512,256))
    f.step(20)
    #expect(f.effects.stains.map { $0.tile.palette } == [0,0,0,6])
    #expect(f.effects.stains.last?.tile.pageOrigin == SIMD2(512,256))
}

@Test func combatBloodSurfaceEdges() throws {
    for material in [0,1,6,7,8,11,12] {
        let rejected = [0,7,12].contains(material)
        var f = BloodFixture()
        f.hit { _ in BloodSurface(height: 0, material: material) }
        #expect(f.effects.activeCount == (rejected ? 2 : 3))
        #expect(f.effects.splats[0] == (rejected ? -1 : 2))
        f.step(38)
        #expect(f.effects.stains.count == (rejected ? 0 : 1))
    }
    for difference in [818,819,820] {
        var f = BloodFixture()
        f.hit { _ in BloodSurface(height: -4096-difference, material: 1) }
        #expect(f.effects.splats[0] == (difference <= 819 ? 2 : -1))
        for probe in 0..<4 {
            var edge = BloodFixture(), taps = [SIMD2<Int>]()
            edge.hit()
            edge.step(11)
            #expect(edge.effects.stains.isEmpty && edge.effects.splats[0] == 2)
            edge.step { point in
                taps.append(point)
                return BloodSurface(height: taps.count == probe+1 ? difference : 0, material: 1)
            }
            #expect(taps == [[-416,-345],[-1248,-345],[-832,71],[-832,-761]])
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
        f.step(target-tick, rain: wet)
        tick = target
        let mark = try #require(f.effects.stains.first)
        #expect(mark.slot == 2 && mark.position == [-832,0,-345] && mark.pattern == 2 && mark.size == 13)
        #expect(mark.time == age && mark.intensity == intensity && mark.radius * 4096 == Float(radius))
        #expect(mark.phase == (target < 32 ? .growing : .settled))
    }
    try sample(13,241,249,20)
    try sample(14,403,237,61)
    try sample(16,727,211,144)
    try sample(20,1375,160,309)
    try sample(31,3157,128,416)
    try sample(32,3264,128,416)
    var dry = f
    try sample(33,3426,128,416,wet: true)
    try sample(41,4722,128,416,wet: true)
    try sample(42,4884,127,416,wet: true)
    try sample(43,5046,127,416,wet: true)
    try sample(980,156840,33,416,wet: true)
    try sample(981,157002,32,416,wet: true)
    try sample(982,157164,32,416,wet: true)
    try sample(1277,204800,32,416,wet: true)
    try sample(1281,204800,32,416)
    dry.step(1249)
    #expect(dry.effects.stains.first?.time == 3264 && dry.effects.stains.first?.intensity == 128)
}

@Test func combatStainReplacement() throws {
    var f = BloodFixture()
    f.hit()
    f.step(38)
    for i in 1..<150 {
        f.hit(i%17-8, i%11-5)
        f.step(38)
    }
    #expect(f.effects.stains.count == 150 && f.effects.splats[0] == 88)
    #expect(f.effects.splats.allSatisfy { $0 >= 0 })
    var reversed = f
    reversed.camera.yaw = .pi
    reversed.hit()
    reversed.step()
    let alternate = try #require(reversed.effects.stains.first { $0.phase == .retiring })
    #expect(alternate.slot == 85 && alternate.position == [-32670,0,13308])

    f.hit()
    #expect(f.effects.splats[0] == 100 && !f.effects.splats.contains(157))
    #expect(f.effects.activeCount == 153)
    for t in 1...22 {
        f.step()
        let old = f.effects.stains.first { $0.slot == 157 }
        if t < 21 {
            let mark = try #require(old)
            #expect(mark.phase == .retiring && mark.row == 7 && mark.radius * 4096 == 544)
            #expect(mark.position == [33146,0,-11487] && mark.time == t * 162)
            #expect(mark.intensity == 128 - (t-1) * 162 * 8 / 204)
        } else {
            #expect(old == nil && f.effects.stains.count == 150)
        }
    }
}

// MAP0_S00.header, game_boot/load_screen.c and Particle_EnvironmentSet.
// The PAL header has a four-byte displacement after the first pointers.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatParticleBuffer() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let map = try Library(url: URL(fileURLWithPath: path)).file("VIN/MAP0_S00.BIN")
    try map.check(0, 0x60)
    #expect(map.u16(0x1a) == 0x0201) // environment 2, snow enabled, rain disabled
    #expect(map.u16(0x54) == 200 && map.u16(0x5c) == 150)
    #expect(map.u32(0x58) - map.u32(0x50) == map.u16(0x54) * 20)
}

@Test func combatStainDistanceLimits() throws {
    var f = BloodFixture()
    f.hit()
    f.step(38)
    let mark = try #require(f.effects.stains.first)
    for offset in [-1,0,1] {
        var seen = f
        seen.camera.position = mark.point + [Float(20*4096 + offset)/4096,0,0]
        seen.step()
        #expect(seen.effects.stains.isEmpty == (offset > 0))
        #expect(seen.effects.splats[0] == mark.slot)
        // The retirement test uses the focus 2 m ahead, not the eye.
        var far = f
        far.camera.position = mark.point + [Float(80*4096 + offset)/4096,0,2]
        far.hit()
        #expect(far.effects.splats.contains(mark.slot) == (offset <= 0))
    }
}

// ae9ba34 EUR env_effects.c 1174–1285 and 1610–1720, native POLY_FT4
// order. Number the tile's corners as x + 2*y. The tables differ by
// swapping U and V, even for the same low three orientation bits.
@Test func combatTileCorners() {
    func order(_ tile: CombatTile) -> Int {
        (0..<4).reduce(0) { result,index in
            let sample = tile.texel(index)
            return result * 10 + (sample.x & 31) / 31 + 2 * ((sample.y & 31) / 31)
        }
    }
    for (kind, expected) in [(CombatTile.Kind.blood,[213,2031,2301,123,3120,1302,1032,3210]),
                             (.stain,[123,1032,1302,213,3210,2301,2031,3120])] {
        for (i,value) in expected.enumerated() {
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
    for shotgun in [false,true] {
        var f = BloodFixture()
        f.effects.shoot(at: .zero, yaw: 0, pitch: 1024, weapon: shotgun ? .shotgun : .handgun, random: &f.random)
        let rows = shotgun
            ? [[98,0,48],[98,133,89],[98,320,97],[112,469,86],[130,653,73],[147,828,60],
               [160,965,50],[172,1095,40],[190,1282,27],[205,1434,15],[221,1597,4]]
            : [[98,0,48],[98,185,105],[98,346,95],[114,515,83],[128,664,72],[142,812,61],
               [160,999,47],[176,1162,35],[191,1314,24],[207,1476,12]]
        #expect(f.effects.flash == nil && f.effects.sprites.isEmpty)
        for t in 1...12 {
            f.step()
            if t <= 2 {
                let flash = try #require(f.effects.flash)
                #expect(flash.elapsed == t * 162 && flash.roll == 338 && !flash.mirrored)
                #expect(flash.tile.texel(0) == [224,128] && flash.tile.texel(3) == [255,159])
                // libkmath.s 404–510, GPL/GPF with 12-bit shifts. Raw
                // registers at roll 338 for strips 0, 2 and 5, in Q8.
                let corners: [[SIMD3<Int>]] = shotgun ? [
                    [[-2,-26,34],[21,-15,33],[-12,-6,0],[11,5,-1]],
                    [[21,14,33],[-2,25,34],[11,-6,-1],[-12,5,0]],
                    [[-22,-15,33],[0,-26,34],[-12,5,-1],[11,-6,0]]
                ] : [
                    [[0,-22,47],[18,-13,47],[-10,-5,0],[9,4,-1]],
                    [[18,12,47],[0,21,47],[8,-5,-1],[-9,4,0]],
                    [[-19,-13,47],[-1,-22,47],[-9,4,-1],[8,-5,0]]
                ]
                for (i,expected) in zip([0,2,5], corners) {
                    let vertices = flash.strip(i).map { ParticlePoint(particle: $0) &>> 4 }
                    #expect(vertices == expected)
                }
            } else {
                #expect(f.effects.flash == nil)
            }
            if t == 1 {
                #expect(f.effects.sprites.map(\.row) == (shotgun ? [5,6,7,5,6] : [5,6,7]))
                #expect(f.effects.sprites.map { $0.tile.texel(0).y } ==
                        (shotgun ? [160,192,224,160,192] : [160,192,224]))
            }
            if t <= rows.count {
                let first = try #require(f.effects.sprites.first)
                let row = rows[t-1]
                #expect(first.position == [row[0],118,125])
                #expect(first.sample == row[1] && first.intensity == row[2])
                #expect(first.tile.texel(3) == [255,191])
            } else if t == 11 {
                #expect(f.effects.sprites.map(\.intensity) == [7,2])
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
            let age = 134 + (t-1)*162
            #expect(first.pattern == 12 && first.sample == age && first.position == [83,-4013,227])
            #expect(first.intensity == max(0,255 - age*16/327))
            #expect(first.tile.texel(0) == [192,min(7,age/327)*32+31])
            #expect(first.tile.texel(3) == [223,min(7,age/327)*32])
        } else {
            #expect(f.effects.sprites.isEmpty)
        }
    }
}

// ae9ba34 EUR. Record only the deterministic calls in a practice room
// with fixed stats, no weather and FloorType_Default. Each fragment
// starts with the same seed. The two patrol distances always take both
// short-circuit tests. Use the original voice timers, shot and blood
// loops, and an independent 64-bit calculation for the raw samples.
@Test func combatRandomOrder() throws {
    for distance: Float in [25, 2, 0.55] {
        let miss = distance == 25, shotgun = distance == 2, bite = distance < 1
        let last = miss ? 96 : shotgun ? 51 : 39
        let health = shotgun ? 600 : 210
        var f = RangeFixture(distance: distance, health: health, random: CombatRandom(recording: true))
        if shotgun { f.tap(.select(.shotgun)) }
        if !bite { f.tap(.attack) }
        var expected = [CombatRandom.Draw]()
        var seed = 1514
        func roll(_ caller: CombatRandom.Caller, _ count: Int = 1, dog: Int? = nil) {
            for _ in 0..<count {
                seed = (1664525 * seed + 1013904223) % 4294967296
                expected.append(.init(actor: dog, caller: caller, value: seed / 131072))
            }
        }

        for t in 1...last {
            if bite {
                if t == 16 { f.tap(.attack) }
                f.scene.tick(CombatStep(vCount: 317), player: &f.player, controls: [], running: false, collision: f.collision)
            } else {
                f.advance(1)
            }
            roll(.footsteps, 2)
            if t == last {
                roll(.flash, 2)
                roll(.smokeSpawn, shotgun ? 22 : 12)
                if shotgun {
                    // Combat_AttackUpdate 579–592 and Ray_TraceSetup,
                    // func_8006EEB8, Combat_HitApply, func_8005F6B0.
                    // Yaw 2048, pitch 959. Floor type 0 rejects each
                    // drop after the three position draws.
                    for pellet in 0..<12 {
                        roll(.radius)
                        roll(.angle)
                        if [0,2,3,4,8,9,11].contains(pellet) {
                            roll(.damage)
                            roll(.blood, 14)
                            roll(.drop, 3)
                        }
                    }
                } else {
                    roll(.spread)
                    roll(.radius)
                    roll(.angle)
                    if !miss {
                        roll(.damage)
                        roll(.blood, 22)
                        roll(.drop, 6)
                    }
                }
            }

            // Groaner_ControlRunForward, WalkForward and
            // sharedFunc_800E71E8. Raw vCount advances AI on each
            // positive update. Native AI polls at 25 Hz and on entry.
            for dog in 0...1 {
                let far = dog == 1 || miss
                if t == 1 { roll(.voice, dog: dog) }
                if t == 2 {
                    roll(.steering, far ? 16 : 1, dog: dog)
                    if !far && shotgun { roll(.decision, dog: dog) }
                }
                if far && t >= 3 && (t == 3 || bite || t * 25 / 120 != (t - 1) * 25 / 120) {
                    roll(.patrol, 2, dog: dog)
                }
                if bite && dog == 0 && t == last {
                    roll(.damage, dog: 0)
                    roll(.blood, 14, dog: 0)
                    roll(.drop, 3, dog: 0)
                }
                if bite && dog == 1 && (27...38).contains(t) { roll(.voice, t == 38 ? 2 : 1, dog: 1) }
                if miss && dog == 1 && (63...72).contains(t) { roll(.voice, t == 72 ? 2 : 1, dog: 1) }
                if miss && dog == 0 && (67...85).contains(t) { roll(.voice, t == 85 ? 2 : 1, dog: 0) }
                roll(.pitch, dog: dog)
            }
            if t == last { roll(.smokeUpdate, shotgun ? 5 : 3) }
            try #require(f.scene.random.draws?.count == expected.count, "distance \(distance), update \(t)")
        }

        let draws = try #require(f.scene.random.draws)
        if let n = draws.indices.first(where: { draws[$0] != expected[$0] }) {
            Issue.record("distance \(distance), draw \(n + 1) expected \(expected[n]), got \(draws[n])")
        }
        #expect(draws.count == (miss ? 553 : shotgun ? 425 : 329))
        #expect(f.scene.random.seed == UInt32(seed))
        #expect(f.scene.target == (miss ? nil : 0))
        #expect(f.scene.dogs.map(\.phase) == [miss ? .patrol : .leap, .patrol])
        #expect(f.scene.dogs[0].healthQ12 == health * 4096 - (miss ? 0 : shotgun ? 1443750 : 439700))
        #expect(f.scene.dogs[1].healthQ12 == health * 4096)
        #expect(f.scene.injury.pending == (bite ? 36810 : 0))
        if miss { #expect(f.scene.effects.sprites.allSatisfy { $0.smoke }) }
        if bite {
            f.scene.tick(CombatStep(vCount: 634), player: &f.player, controls: [], running: false, collision: f.collision)
            #expect(f.scene.injury.health == 335980)
        }
    }
}

// ae9ba34 EUR vc_main.c 365–396 and 871–961. Two Groaners in slot
// order at X 1 and 2. Carry deathTimer across both 0 and -1 health.
@Test func combatCameraChoice() {
    var actors = [CameraEnemy.Actor(position: [1,0,0], health: 1, knockedDown: false),
                  CameraEnemy.Actor(position: [2,0,0], health: 1, knockedDown: false)]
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
    actors[0].position = [2,7,0]
    #expect(choose() == 0)  // horizontal tie, first slot
    actors[0].health = -1
    #expect(choose(1) == 0)  // positive health reset the timer
    actors[0].position = [9,0,-12]
    actors[1].position = [15,0,0]
    #expect(choose() == nil)
    actors[1].position.x -= 1.0/4096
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
    #expect(zones.filter(\.requiresEnemy).map(\.id) == [76,77])
    #expect(zones.filter(\.excludesEnemy).map(\.id) == [1,73,74,75])

    // Toggle the enemy in place. A disabled previous road must not
    // retain its hysteresis margin. The initial cut is supplied by SHR.
    var roads = CameraRoads(zones)
    let crossings: [(Float,Float,[Int],[Bool])] = [
        (-6.0703125,-152.95703125,[26,26,26],[true,false,false]),
        (4.3125,-266,[73,76,73],[true,true,true]),
        (2,-267,[74,76,74],[true,false,false]),
        (2,-273,[75,77,75],[true,true,true]),
        (4.3125,-270,[74,77,74],[true,false,true]),
        (180,-117,[1,0,1],[false,false,false])
    ]
    for (x,z,ids,cuts) in crossings {
        for i in ids.indices {
            let cut = roads.select(at: [x,z], travel: [0,1], hasEnemy: i == 1)
            #expect(roads.current?.id == ids[i])
            #expect(cut == cuts[i])
        }
    }

    let start = SIMD3<Float>(-24864,0,-626512) / 4096
    let eye = SIMD3<Float>(-22744,10239,-636529) / 4096
    let lens = EventLens()
    var subject = CameraSubject(position: start, yaw: .pi, speed: 0, turnRate: 0, heading: .pi)
    var tracker = CameraEnemy.Tracker()
    let turn = Float.pi / 2048
    // Distance in, distance measured by vwRet3DLength, forward reach,
    // yaw and pitch after vcAdjustWatchYLimitHighWhenFarView. At 15 m
    // the slot is absent. Self-view rate is zero on this chase road.
    let samples: [(Int,Int?,Int,Int,Int)] = [
        (61440,nil,40960,-2021,193), (61439,61424,40960,-2021,193),
        (16385,16384,13517,-1989,197), (16384,16384,13517,-1989,197),
        (16383,16383,13516,-1989,197), (12288,12288,9421,-1977,235),
        (8193,8193,5326,-1958,290), (8192,8192,5325,-1958,290), (8191,8191,5324,-1958,290),
        (6963,6963,4096,-1951,311), (6962,6962,4096,-1951,311),
        (4096,4096,2410,-1938,345), (0,0,1638,-1931,363)
    ]
    func check(_ x: Int, _ distance: Int?, _ reach: Int, _ yaw: Int, _ pitch: Int,
               health: Int = 1, delta: Int = 164) {
        subject.enemy = tracker.update(center: subject.center, elapsed: delta, aimedAt: nil, count: 1) { _ in
            .init(position: start + [Float(x)/4096,0,0], health: health, knockedDown: false)
        }
        #expect(subject.enemy?.distance == distance)
        #expect(subject.enemy?.slot == (distance == nil ? nil : 0))
        if let enemy = subject.enemy {
            let at = enemy.farWatch(from: subject, size: .wide)
            #expect((at - start) * 4096 == SIMD3<Float>(0,2864,Float(reach)))
        }
        for far in [false,true] {
            var camera = RoadCamera(zones: zones)
            camera.update(subject, seconds: 164/4096, farView: far, lens: lens)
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
    for (x,distance,reach,yaw,pitch) in samples {
        check(x,distance,reach,yaw,pitch)
    }
    // Move the final actor to 1 m and release its target slot.
    check(4096,4096,2410,-1938,345, health: 0, delta: 6143)
    check(4096,4096,2410,-1938,345, health: -1, delta: 1)
    check(4096,nil,40960,-2021,193, health: -1, delta: 1)
}

// World integration. Match the camera before each player/NPC step, then
// repeat the same input at three display rates. Include release and reset.
private func checkStreetCamera(_ initial: World, map: MapScene) throws {
    // The solver and the mounted combat camera must receive the same
    // actor snapshot. Compare a second solver with no NPCs to prove
    // the encounter actually affects framing while F is held.
    var world = initial
    var expected = RoadCamera(zones: map.cameraZones)
    var empty = expected
    var previous = try #require(world.visiblePlayer)
    var subject = CameraSubject(previous)
    expected.update(subject, seconds: 0)
    empty.update(subject, seconds: 0)
    world.combatKey(.aim, down: true)
    var clock = EventClock(hz: 120)
    var tracker = CameraEnemy.Tracker()
    var diverged = false
    for _ in 0..<240 {
        let player = try #require(world.visiblePlayer)
        let dogs = try #require(world.combat?.dogs)
        subject = CameraSubject(player, turnRate: (player.yaw - previous.yaw).wrapped / (1.0/120))
        empty.update(subject, seconds: 1.0/120, farView: true)
        subject.enemy = tracker.update(center: subject.center, elapsed: clock.tick(), aimedAt: nil,
                                       count: dogs.count) { i in
            .init(position: dogs[i].position, health: dogs[i].healthQ12, knockedDown: false)
        }
        expected.update(subject, seconds: 1.0/120, farView: true)
        world.advance(seconds: 1.0/120, controls: [.farView], running: false)
        #expect(world.camera.position == expected.pose.position)
        #expect(world.camera.yaw == expected.pose.yaw && world.camera.pitch == expected.pose.pitch)
        if abs(expected.pose.pitch - empty.pose.pitch) > 0.005 { diverged = true }
        previous = player
    }
    #expect(diverged)

    func replay(_ hz: Int) throws -> [SIMD3<Float>] {
        var world = initial
        world.combatKey(.aim, down: true)
        var samples = [SIMD3<Float>]()
        var nearest = Float.infinity
        let spawn = try #require(world.visiblePlayer?.groundPosition)
        for t in 0..<(hz * 3) {
            let input: Set<Control> = t < 2 * hz ? [.farView] : []
            world.advance(seconds: 1.0 / Double(hz), controls: input, running: false)
            if let dog = world.combat?.dogs.first {
                nearest = min(nearest, simd_distance(dog.point, spawn))
            }
            if (t + 1) % (hz / 10) == 0 {
                #expect(world.fieldOfView(gameplay: world.defaultFOV) == PALCamera.fov())
                samples.append(world.camera.position)
                samples.append([world.camera.yaw,world.camera.pitch,0])
            }
        }
        #expect(nearest < 2)
        world.reset()
        #expect(world.camera.position == initial.camera.position)
        #expect(world.camera.yaw == initial.camera.yaw && world.camera.pitch == initial.camera.pitch)
        return samples
    }
    let at120 = try replay(120)
    let at60 = try replay(60)
    let at30 = try replay(30)
    #expect(at30 == at60 && at60 == at120)
}

// EUR ae9ba34, weapon_data.c, WEAPON_ATTACK, combat.c:20-26, 447-457.
// Each entry is 0x18 bytes in the matched 70-row array at 0x800ad0c4.
// The gun slots use 0x00 and 0x5c for the spread byte. Zero upper
// nibble means a step of 16. Kick/stomp here precede the finisher bonus.
@Test func combatActiveWeaponRows() throws {
    let melee: [(MeleeSweep.Attack, Int, Int, Int, Int, Int, Int, Int, SIMD3<Int>)] = [
        (.light,    1, 70, 3,  7, 4, -409, 4096, [1638,2048,1228]),
        (.kick,     8,100, 2, 13, 7,    0, 2048, [819,1228,1638]),
        (.stomp,    9,100, 3,  8, 5,    0,  409, [819,1228,1638]),
        (.heavy,   11, 90, 4, 12, 6, -409, 4096, [1638,819,1228]),
        (.chained, 21, 50, 3,  5, 3, -409, 4096, [1638,2048,1228]),
        (.bite,    43, 10, 2,  8, 2,  409, 1638, [1228,1228,0])
    ]
    for (attack, row, damage, blood, start, count, lo, hi, box) in melee {
        #expect(attack.rawValue == row && attack.damage == damage && attack.bloodSize == blood)
        #expect(attack.window == start...(start + count))
        #expect(attack.limits.min == lo && lo + attack.limits.length == hi)
        #expect(attack.limits.size == box)
    }
    #expect(Weapon.pipe.gun == nil && Weapon.pipe.capacity == 0)
    for (weapon, row, capacity, damage, blood, pellets, error, ring, step) in [
        (Weapon.handgun, 32, 15, 100, 3, 1, 68, 4096, 16),
        (Weapon.shotgun, 34,  6,  50, 2,12,170,  341,  5)
    ] {
        let gun = try #require(weapon.gun)
        #expect(gun.row == row && gun.capacity == capacity && gun.range == 12)
        #expect(gun.damage == damage && gun.bloodSize == blood)
        #expect(gun.pellets == pellets && gun.inaccuracy == error)
        #expect(gun.ring == ring && gun.step == step)
    }
}

// Direct calls on the player's disc. Addresses come from EUR sym.bodyprog.txt
// and object offsets, independently checked in Tools/SH1Analysis/combat_pal.py.
// The last call belongs to the Groaner jump handler in combatGroanerDispatch.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatPALBindings() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let start = try disc.file("VIN/MAP0_S00.BIN")
    let street = try disc.file("VIN/MAP2_S00.BIN")
    try start.check(0, 0xd824)
    try street.check(0, 0x1b660)
    func jal(_ address: Int) -> Int { 0x0c000000 | ((address >> 2) & 0x03ffffff) }
    for pc in [0xc3e8, 0xd820] { #expect(start.u32(pc) == jal(0x80089cc8)) } // AttackPerform
    #expect(street.u32(0x6914) == jal(0x8006d5f0)) // GeomAndCharaTraceGet
    for pc in [0x13410, 0x137f4] { #expect(street.u32(pc) == jal(0x8006d724)) } // Alt
    for pc in [0x19110, 0x19274] { #expect(street.u32(pc) == jal(0x80089fc4)) } // AttackUpdate
    #expect(street.u32(0x1b608) == 0x24040001) // requested
    #expect(street.u32(0x1b614) == 0x24050000 | MeleeSweep.Attack.bite.rawValue)
    #expect(street.u32(0x1b628) == 0x2442f334) // Y - 3276
    #expect(street.u32(0x1b654) == 0x24020400) // pitch 1024
    #expect(street.u32(0x1b65c) == jal(0x80089cc8))
}

// ae9ba34 EUR, Player_UpperBodyMainUpdate 3252, 3654 and its nested
// Player_CombatAnimUpdate 2798/3193, before Player_CombatUpdate. Isolated
// with an aligned target, bank 4, delta 162, aim from update 1, fire held
// from 36. Stub the slot search, clear the outgoing request after each tick.
// Match the actual request key and the Q12 seconds returned by func_8007FD2C.
@Test func combatAimClock() {
    var f = RangeFixture(distance: 6, health: 500)
    f.scene.key(.aim, down: true)
    let checkpoints = [12:0, 13:0, 14:162, 25:1944, 35:3564, 36:3726, 37:3888,
                       38:4050, 39:4212, 47:5508, 48:5670, 49:0, 50:162, 51:324, 52:486]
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
    for (time, radius) in [(0,119), (2048,119), (2049,119), (2082,118), (2268,115),
                           (2430,112), (2754,107), (3402,96), (4050,85), (4374,80),
                           (5103,68), (6163,50), (8191,17), (8192,17), (9000,17)] {
        #expect(GunAttack.handgun.spreadRadius(aimTime: time, target: nil) == radius)
    }
    for (x, expected) in [(8255,0), (8256,60), (8257,60), (16511,60), (16512,119), (16513,119)] {
        #expect(GunAttack.handgun.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [x,0,0])) == expected)
    }
    let cases: [(SIMD3<Int>, [Int])] = [
        ([11675,11577,1017], [60,144,58,141]), ([8192,1023,64], [60,144,13,32]),
        ([8192,1023,0], [0,144,0,32]), ([8192,1024,0], [60,144,13,32]),
        ([16384,2047,0], [60,144,59,141]), ([16384,2048,0], [119,144,117,141]),
        ([1295,2590,11], [0,144,0,0]), ([2887,2311,1111], [0,144,0,3])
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
    let headings = [0,3944,3761,3677,3677,3677,3677,3677,3677,3677,3932,3936,3936]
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
    for (delta, body) in [(-129,3944), (-128,3944), (-127,3969), (127,127), (128,151), (129,151)] {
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
        let rig = CombatRig(body: { _ in
            BodyVolume(center: [-1,0.6,-2], bottom: 0.3, top: 0.8, radius: 0.25)
        }, foot: { _, _ in
            MeleeLine(hand: .zero, direction: [0,0,-1])
        }, grip: { _, _, _, _, _, _ in
            ([0,0.8,0], [0,0.6,-0.75])
        })
        var scene = CombatScene(collision: collision, rig: rig, spawns: [[0,-30]])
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
    let rig = CombatRig(body: { _ in
        BodyVolume(center: [-3,0.6,-4], bottom: 0.3, top: 0.8, radius: 0.25)
    }, foot: { player, _ in
        MeleeLine(hand: player.position + [0,0.2,0], direction: [0,0,-1])
    }, grip: { player, _, _, _, _, _ in
        (player.position + [0,0.8,0], player.position + [0,0.6,-0.75])
    })
    var scene = CombatScene(collision: collision, rig: rig, spawns: [[0,-30]])
    var player = TownPlayer(collision: collision)
    player.place(at: .zero, facing: 0, collision: collision)
    scene.aimRules.extraAutoAiming = false
    scene.key(.select(.shotgun), down: true)
    scene.key(.aim, down: true)
    for tick in 1...16 {
        if tick == 11 || tick == 15 {
            player.place(at: [tick == 11 ? -2 : -1,0], facing: player.yaw, collision: collision)
        }
        scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: collision)
        let headings = [0,3944,3761,3677,3677,3677,3677,3677,3677,3677,3932,3936,3936,3936,3936,3936]
        #expect(GroanerMovement.units(player.yaw) & 4095 == headings[tick-1], "update \(tick)")
        #expect(scene.target == 0 && scene.phase == (tick < 13 ? .raising : .aiming))
        #expect(scene.flex.yaw == (tick == 11 ? -255 : tick >= 15 ? -142 : 0), "update \(tick)")
    }
}

// EUR ae9ba34 func_80070DF0 565–645 and arms/legs rows 48–51. Isolated
// with step 162, a fixed incoming right foot at zero, targets X=±2048,
// Z=2048, initial yaw zero and key 503. Math_ShortestAngleGet is original,
// sine and ratan2 use host rounding. Compare the incoming box and outgoing
// pose separately. Release clears the slot before the NPC death update.
@Test func combatFinisherPlayback() {
    for stomp in [false,true] {
        let move = FinishingMove(slot: 1, action: stomp ? .stomp : .kick)
        var action = FinisherPlayback(move, from: 503)
        let step = CombatStep(vCount: 625)
        let bearing = stomp ? 3584 : 512
        let hit = stomp ? 18 : 24
        let end = stomp ? 29 : 42
        let keys = stomp ? [493,494,495] : [470,471,472]
        let fractions = stomp ? [2872,2016,1160] : [1832,976,120]
        let offsets: [SIMD2<Int>] = stomp ? [[-334,-302],[-395,-357],[-455,-412]] :
                                              [[-547,495],[-607,551],[-668,606]]
        var heading = 0
        for tick in 1...end {
            if tick == hit {
                let frozen = action.advance(CombatStep(vCount: 0), heading: heading, bearing: bearing)
                #expect(frozen.yaw == heading && frozen.offset == nil)
                #expect(action.box == offsets[0])
            }
            let update = action.advance(step, heading: heading, bearing: bearing)
            heading = update.yaw
            #expect(heading == ((stomp ? -96 : 96) * min(5,tick)) & 4095)
            if tick <= 5 {
                #expect(action.footPose.frame == 503 && action.playback.blend == tick * 810)
            } else if tick == 6 {
                #expect(action.footPose.frame == (stomp ? 485 : 457) && action.playback.time == 0)
            }
            if (hit-1...hit+1).contains(tick) {
                let i = tick - hit + 1
                #expect(action.playback.key == keys[i] && action.playback.time & 4095 == fractions[i])
                #expect(action.box == offsets[i])
                let player = ActorCylinder.harry([2,0,1], box: action.box)
                #expect(player.point == [2,1])
                #expect(player.inner?.center.x == 2 + Float(offsets[i].x)/4096)
                #expect(player.inner?.center.z == 1 - Float(offsets[i].y)/4096)
            }
            if tick < hit { #expect(update.offset == nil) }
            if tick == hit { #expect(update.offset == (stomp ? 8 : 13)) }
            #expect(action.released == (tick == end))
            #expect(action.slot == (tick == end ? nil : 1))
            if tick >= end - 1 { #expect(action.playback.complete) }
        }
        #expect(action.box == .zero)
    }
    for (angle, expected) in [(95,0), (96,96), (97,96), (-95,0), (-96,4000), (-97,4000), (2048,4000)] {
        var action = FinisherPlayback(FinishingMove(slot: 0, action: .kick), from: 503)
        #expect(action.advance(CombatStep(vCount: 625), heading: 0, bearing: angle).yaw == expected)
    }
}

@Test func combatFinisherExit() {
    for stomp in [false,true] {
        var f = RangeFixture(distance: 0.6, health: 165, second: [-5.5,-120])
        f.tap(.attack)
        f.advance(270)
        f.scene.key(.attack, down: true)
        if !stomp { f.scene.key(.attack, down: false) }
        f.advance(stomp ? 18 : 9)
        f.scene.key(.attack, down: false)
        #expect(f.scene.actionFrom != nil && f.scene.actionBlend == 0)
        f.advance(stomp ? 127 : 187)
        let end = stomp ? 502 : 484
        #expect(f.scene.fullBody?.frame == end && f.scene.finisher?.slot == 0)
        #expect(f.scene.dogs[0].healthQ12 == 0)
        f.advance(1)
        #expect(f.scene.finisher?.slot == nil && f.scene.fullBody?.frame == end)
        #expect(f.scene.dogs[0].healthQ12 == -1)
        f.advance(1, controls: [.forward])
        #expect(f.scene.finisher == nil && f.scene.fullBody == nil)
        // In the reference, state None first links both masks to 503,
        // even with Forward already held. Then WalkForward can enter.
        #expect(f.player.sample.frame == end)
        #expect(f.player.sample.next == 503)
        #expect(f.player.sample.fraction == 170.0 / 4096)
        f.advance(22, controls: [.forward])
        #expect(f.player.sample.frame == end)
        f.advance(2, controls: [.forward])
        #expect(f.player.sample.frame == 503)
        f.advance(8, controls: [.forward])
        #expect(f.player.action == .walk && f.player.speed > 0)
        #expect(f.scene.status.rounds == 14 && f.scene.target == nil)
    }
}

// ae9ba34 EUR. Isolated Groaner_Init (MAP2_S00), Rng_Rand16,
// Savegame_EnemyStateUpdate and player_control.c 7373–7391, 8159–8172.
// Two successive slots. Only event 134 and mapIdx are supplied. No
// control, voice or FX calls between spawn and the two save decisions.
@Test func combatDifficulty() {
    func pair(_ mode: CombatDifficulty, seed: UInt32, early: [Int], later: [Int],
              afterSpawn: UInt32, remaining: Int, afterFalls: UInt32) {
        for flag in [false, true] {
            var random = CombatRandom(seed: seed, recording: true)
            let rules = CombatRules(difficulty: mode, laterTown: flag)
            let a = GroanerStats(random: &random, rules: rules)
            let b = GroanerStats(random: &random, rules: rules)
            #expect(a.healthQ12 == early[0] && b.healthQ12 == early[2])
            #expect([a.speedQ12, b.speedQ12] == (flag ? later : [early[1], early[3]]))
            #expect(random.seed == afterSpawn)
            #expect(random.draws?.count == (mode == .easy ? 4 : 6))
            var mask = 3
            if mode.removesEnemy(random: &random) { mask &= ~1 }
            if mode.removesEnemy(random: &random) { mask &= ~2 }
            #expect(mask == remaining)
            #expect(random.seed == afterFalls)
        }
    }
    pair(.easy, seed: 1514, early: [887122,3132,875490,3064], later: [3524,3447],
         afterSpawn: 3052196542, remaining: 0, afterFalls: 3052196542)
    pair(.normal, seed: 1514, early: [887122,3456,883446,3475], later: [3889,3910],
         afterSpawn: 2817757344, remaining: 0, afterFalls: 2817757344)
    pair(.hard, seed: 1514, early: [887122,4862,883446,4888], later: [4862,4888],
         afterSpawn: 2817757344, remaining: 1, afterFalls: 2987664082)
    // 3 doubles only on Hard. 7 doubles the second slot on both modes.
    pair(.normal, seed: 3, early: [867933,3445,885683,3216], later: [3876,3619],
         afterSpawn: 3714889393, remaining: 0, afterFalls: 3714889393)
    pair(.hard, seed: 3, early: [1735866,4846,885683,4524], later: [4846,4524],
         afterSpawn: 3714889393, remaining: 0, afterFalls: 1668571147)
    pair(.normal, seed: 7, early: [867984,3152,1781070,3386], later: [3547,3810],
         afterSpawn: 3675562389, remaining: 0, afterFalls: 3675562389)
    pair(.hard, seed: 7, early: [867984,4434,1781070,4763], later: [4434,4763],
         afterSpawn: 3675562389, remaining: 2, afterFalls: 228089999)

    for (mode, gate, town) in [(CombatDifficulty.easy,20480,3752), (.normal,10240,5003), (.hard,7372,7504)] {
        for location in [Location.opening, .town] {
            var injury = PlayerInjury(difficulty: mode, location: location)
            injury.contact(5003, from: 0)
            #expect(injury.receive(heading: 0, changingGait: false) == true)
            #expect(injury.health == 409600 - (location == .opening ? 10006 : town))
            for _ in 1...28 { _ = injury.advance(delta: 164) }
            #expect(!injury.reacting && injury.protection == 4428)
            _ = injury.advance(delta: gate - 4429)
            #expect(injury.protection == gate - 1)
            _ = injury.advance(delta: 1)
            #expect(injury.protection == gate)
            _ = injury.advance(delta: 0)
            #expect(injury.protection == gate)
            _ = injury.advance(delta: 1)
            #expect(injury.protection == nil)
        }
    }
}

// ae9ba34 sharedFunc_800E33DC_2_s00, npc_main.c:20–26. Seeds
// produce 1227, 1228 and 1229 on the first Rng_RandQ12 respectively.
@Test func combatFallPersistence() {
    let arena = RangeFixture(distance: 6).collision
    for (seed, removed) in [(3951,false), (1369,true), (2573,true)] {
        var random = CombatRandom(seed: UInt32(seed), recording: true)
        random.actor = 1
        var dog = Groaner([0,0], collision: arena, stats: GroanerStats(healthQ12: 210*4096, speedQ12: 4096))
        func step(_ count: Int) {
            dog.advance(CombatStep(vCount: count), towards: [0,0,6], awake: true, canAttack: true,
                        collision: arena, random: &random, difficulty: .hard)
        }
        dog.hit(damageQ12: 110 * 4096, heading: 0)
        step(0)
        #expect(dog.phase == .fall && !dog.removedOnReentry && random.draws?.count == 0)
        step(625)
        #expect(dog.hp == 100 && dog.removedOnReentry == removed)
        #expect(random.draws?.first?.caller == .enemyState && random.draws?.first?.actor == 1)
        dog.hit(damageQ12: 100 * 4096, heading: 0)
        for _ in 1...120 { step(625) }
        #expect(dog.hp == 0 && dog.removedOnReentry == removed)
        #expect(random.draws?.filter { $0.caller == .enemyState }.count == 1)
    }
}

// ae9ba34 EUR combat.c 449–606, 1291–1317, 1406–1421, row 33.
// Isolated pellet, aimed straight along PS1 +Z at half a metre height.
// Rng_SetSeed just before spread. The C hit callback supplies a valid
// enemy and omits blood. Swift must also intersect its cylinder.
@Test func combatRifleShot() throws {
    let rifle = GunAttack.rifle
    #expect(rifle.row == 33 && rifle.capacity == 6 && rifle.pellets == 1)
    for (time, radius) in [(0,59), (2048,59), (2268,57), (4050,42), (5120,34), (8192,8), (9000,8)] {
        #expect(rifle.spreadRadius(aimTime: time, target: nil) == radius)
    }
    for (z, expected) in [(8255,0), (8256,30), (8257,30), (20582,30), (20583,59), (20584,59)] {
        #expect(rifle.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0,0,z])) == expected)
    }
    for (dark, fallen, radius) in [(false,false,30), (true,false,114), (false,true,29), (true,true,111)] {
        let target = ShotTarget(deltaQ12: [11675,11577,1017], fallen: fallen)
        #expect(rifle.spreadRadius(aimTime: 0, target: target, dark: dark) == radius)
    }
    let arena = RangeFixture(distance: 6).collision
    let ray = GunRay(origin: [0,0.5,0], yaw: 0, pitch: 1024)
    func fire(_ z: Float, seed: UInt32, time: Int = 0, target: Bool = true) -> ([ShotContact], CombatRandom) {
        let body = BodyVolume(center: [0,0.5,-z], bottom: 0, top: 1, radius: 0.4)
        let trace = CombatTrace(bodies: [body], collision: arena)
        let victim = ShotTarget(deltaQ12: [0,0,Int(z * 4096)])
        var stream = CombatRandom(seed: seed, recording: true)
        let hits = stream.fire(weapon: .rifle, ray: ray, aimTime: time, target: target ? victim : nil, trace: trace)
        return (hits, stream)
    }
    for (seed,z,damage,push,final) in [(UInt32(1514),Float(8),1301650,SIMD3<Int>(31,-44,2047),UInt32(3052196542)),
                                       (1514,2,1301650,[0,0,2048],3052196542), (42,8,1510600,[28,-7,2048],955863294)] {
        let (hits, stream) = fire(z, seed: seed)
        #expect(hits.count == 1)
        let hit = try #require(hits.first)
        #expect(hit.damage == damage && hit.index == 0)
        #expect(ParticlePoint(particle: hit.impulse) == push)
        #expect(stream.seed == final)
        #expect(stream.draws?.map(\.caller) == [.spread,.radius,.angle,.damage])
    }
    let (near, _) = fire(14.75, seed: 42, time: 8192, target: false)
    #expect(near.count == 1)
    let (far, miss) = fire(15.5, seed: 1514, target: false)
    #expect(far.isEmpty && miss.seed == 2009435163)
    #expect(miss.draws?.map(\.caller) == [.spread,.radius,.angle])
}

// ae9ba34 EUR func_80063A50 type 17 and func_80064334 type 22,
// seed 1514. Same visibility and wind assumptions as combatParticlePackets.
// Smoke drifts after 163, expires after 1433 and draws its last packet.
@Test func combatRifleParticles() throws {
    var f = BloodFixture()
    f.effects.shoot(at: .zero, yaw: 0, pitch: 1024, weapon: .rifle, random: &f.random)
    let packets = [[98,0,48],[98,185,105],[114,346,92],[130,515,77],[144,664,65],
                   [158,812,53],[176,999,37],[192,1162,23],[207,1314,10]]
    for t in 1...11 {
        f.step()
        if t <= 2 {
            let flash = try #require(f.effects.flash)
            #expect(flash.weapon == .rifle && flash.roll == 338 && !flash.mirrored)
            let strips: [[SIMD3<Int>]] = [
                [[2,-15,44],[10,-10,44],[-5,-3,0],[4,2,-1]],
                [[10,9,44],[2,14,44],[4,-3,-1],[-5,2,0]],
                [[-12,-10,44],[-3,-15,44],[-5,2,-1],[4,-3,0]]
            ]
            for (i,expected) in zip([0,2,5], strips) {
                let v = flash.strip(i).map { ParticlePoint(particle: $0) &>> 4 }
                #expect(v == expected)
            }
        } else {
            #expect(f.effects.flash == nil)
        }
        if t <= packets.count {
            #expect(f.effects.sprites.map(\.row) == [5,6,7])
            let smoke = try #require(f.effects.sprites.first)
            #expect([smoke.position.x, smoke.sample, smoke.intensity] == packets[t-1])
        } else if t == 10 {
            #expect(f.effects.sprites.count == 1)
            let last = try #require(f.effects.sprites.last)
            #expect(last.sample == 1410 && last.intensity == 2 && last.row == 6)
        } else {
            #expect(f.effects.sprites.isEmpty)
        }
    }
}

// ae9ba34 EUR. The isolated controller in combatWeaponPose with rows
// 96...113 and relKeyframeIdx 48. Empty search or aligned target,
// ordinary digital controls and vCount 625. No asynchronous asset delay.
@Test func combatRifleActions() {
    func tick(_ f: inout RangeFixture, controls: Set<Control> = []) {
        f.scene.clearSounds()
        f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: controls,
                     running: false, collision: f.collision)
    }
    for spare in [0,6] {
        var f = RangeFixture(distance: 25)
        f.tap(.select(.rifle))
        f.scene.key(.aim, down: true)
        for t in 1...62 {
            if t == 16 {
                f.scene.ammunition = CombatAmmunition(unlimited: false, inventory: [
                    .rifle: .init(loaded: 0, reserve: spare)
                ])
                f.tap(.attack)
            }
            tick(&f)
            if t == 12 { #expect(f.scene.upper.frame == 597 && f.scene.phase == .raising) }
            if t == 13 { #expect(f.scene.phase == .aiming && f.scene.target == nil) }
            if t < 16 { continue }
            #expect(f.scene.effects.flash == nil)
            if spare == 0 {
                #expect(f.scene.sound?.id == (t == 18 ? 1292 : nil))
                #expect(f.scene.status.rounds == 0 && !f.scene.status.reloading)
                if t == 17 { #expect(f.scene.upper.frame == 598 && f.scene.track?.status == 61) }
                if t == 18 { #expect(f.scene.upper.frame == 604 && f.scene.upper.fraction == 2592.0/4096) }
                if t == 22 { #expect(f.scene.upper.frame == 607 && f.scene.phase == .firing) }
                if t == 23 { #expect(f.scene.phase == .aiming) }
                if t == 24 { #expect(f.scene.track?.status == 69 && f.scene.upper.frame == 597) }
            } else {
                #expect(f.scene.sound?.id == (t == 49 ? 1291 : nil))
                #expect(f.scene.status.reloading == (t <= 60))
                #expect(f.scene.status.rounds == (t <= 60 ? 0 : 6))
                #expect(f.scene.status.reserve == (t <= 60 ? 6 : 0))
                if t == 17 { #expect(f.scene.upper.frame == 608) }
                if t == 48 { #expect(f.scene.upper.frame == 632) }
                if t == 49 { #expect(f.scene.upper.frame == 633) }
                if t == 60 { #expect(f.scene.upper.frame == 642) }
                if t == 61 { #expect(f.scene.track?.status == 57 && f.scene.upper.frame == 587) }
            }
        }
    }

    // The native adapter crosses the recoil end at 118. The controller
    // accepts the held action on the first subsequent free Aim update.
    var held = RangeFixture(distance: 25)
    held.tap(.select(.rifle))
    held.scene.key(.aim, down: true)
    held.scene.key(.attack, down: true)
    for i in 1...124 {
        held.advance(1)
        if i == 50 { #expect(held.scene.track?.status == 73 && held.scene.upper.frame == 598) }
        if i == 118 { #expect(held.scene.upper.frame == 607 && held.scene.phase == .firing) }
        if i == 119 { #expect(held.scene.phase == .aiming) }
        if i == 120 { #expect(held.scene.phase == .priming) }
        if i == 122 { #expect(held.scene.track?.status == 61 && held.scene.upper.frame == 598) }
        #expect(held.scene.sound?.id == (i == 51 || i == 123 ? 1290 : nil))
    }

    // PlayerFlag_Unk11 depends on the incoming upper state. The same
    // shot keys play under different statuses for a buffered and a later tap.
    for (tickOfPress, status) in [(1,73), (16,61)] {
        var f = RangeFixture(distance: 25)
        f.tap(.select(.rifle))
        f.scene.key(.aim, down: true)
        for t in 1...38 {
            if t == tickOfPress { f.tap(.attack) }
            tick(&f)
            let shot = max(13, tickOfPress) + 2
            #expect(f.scene.sound?.id == (t == shot ? 1290 : nil))
            if t == shot - 1 { #expect(f.scene.upper.frame == 598 && f.scene.track?.status == status) }
            if t == shot { #expect(f.scene.status.rounds == 5 && f.scene.effects.flash?.weapon == .rifle) }
            if t == shot + 16 { #expect(f.scene.track?.status == 69 && f.scene.upper.frame == 597) }
        }
    }
    // Inject AimTargetLockSwitch + Unk9 immediately after tick 13.
    // The aligned case reads the incoming end key before starting the
    // change row. The perpendicular case must play through that row.
    var aligned = AimSwitch(body: 0, aim: 0, weapon: .rifle, throughAttack: true)
    for t in 1...3 {
        aligned.step(target: 0, extra: true, delta: 162)
        if t == 1 { #expect(aligned.stage == .attack && aligned.key == 588) }
        if t == 2 { #expect(aligned.stage == .attack && aligned.key == 598) }
        if t == 3 { #expect(aligned.stage == .fire) }
    }
    var turn = AimSwitch(body: 0, aim: 0, weapon: .rifle, throughAttack: true)
    for t in 1...14 {
        turn.step(target: 1024, extra: true, delta: 162)
        if t == 10 { #expect(turn.key == 596) }
        if t == 11 { #expect(turn.stage == .turning && turn.key == 597) }
        if t == 12 { #expect(turn.stage == .attack && turn.key == 597) }
        if t == 13 { #expect(turn.stage == .attack && turn.key == 598) }
        if t == 14 { #expect(turn.stage == .fire) }
    }
}

// ae9ba34 EUR 7445–7463 and 8686–8711. Digital input filter runs
// before the two controllers. Unlocked, W held from tick 3, Z released
// at 17. Rotation limits use field_100 and a separate injected lock.
@Test func combatRifleStance() {
    let limits = [0,0,0,0,0,0,28,60,99,140,190,240,294,360,423,500]
    for (n,expected) in limits.enumerated() {
        let v = PlayerFlex.rotation(.rifle, x: 811, y: 785, poll: n, from: 0, immediate: false, delta: 162)
        #expect(v.0 == expected && v.1 == min(384, expected))
    }
    for button in [Control.forward,.backward,.stepLeft,.stepRight,.right] {
        var f = RangeFixture(distance: 25)
        let start = f.player.position
        let yaw = f.player.yaw
        f.tap(.select(.rifle))
        f.scene.key(.aim, down: true)
        for t in 1...26 {
            if t == 17 { f.scene.key(.aim, down: false) }
            f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: t < 3 ? [] : [button],
                         running: false, collision: f.collision)
            if t == 16 { #expect((f.player.yaw != yaw) == (button == .right)) }
            if t <= 17 && button != .right { #expect(f.player.position == start) }
            if button == .forward {
                let speed = f.player.motor?.speed
                if t == 19 { #expect(speed == 0) }
                if (20...22).contains(t) { #expect(speed == 1951) }
                if t == 23 { #expect(speed == 3902) }
                if t == 25 { #expect(speed == 5734 && f.scene.upper.frame == 588) }
                if t == 26 { #expect(f.scene.phase == .lowered) }
            }
        }
    }
}

// Integration with the actual PAL HERO, bank 51, Groaner hit boxes
// and crash-site IPD. Repeat at two presentation frequencies.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatStreetRifle() throws {
    let url = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SH_DISC"]))
    let library = try Library(url: url)
    var world = try World(map: library.map(.opening, loadStory: false), combatAssets: CombatAssets(library))
    world.setUnlimitedAmmunition(false)
    var prior: [CombatSound]?
    for hz in [120,30] {
        world.combatKey(.select(.rifle), down: true)
        world.combatKey(.aim, down: true)
        world.combatKey(.attack, down: true)
        var sounds: [CombatSound] = []
        for t in 1...hz {
            world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
            sounds += world.combat?.sounds ?? []
            if t * 120 / hz < 51 {
                #expect(world.combat?.status.rounds == 6)
            } else {
                #expect(world.combat?.status.rounds == 5)
            }
        }
        let status = try #require(world.combat?.status)
        #expect(status.weapon == .rifle && status.reserve == 6)
        #expect(sounds.filter { $0.sample.id == 1290 }.count == 1)
        #expect(sounds.filter { $0.sample.id == 1286 }.count == 1)
        #expect(status.enemies == 1)
        if let prior { #expect(prior == sounds) }
        prior = sounds
        world.reset()
        #expect(world.combat?.status.enemies == 2 && world.combat?.status.weapon == .handgun)
        #expect(world.combat?.ammunition[.rifle] == .init(loaded: 6, reserve: 6))
    }
}

// ae9ba34 EUR Player_LowerBodyUpdate, Player_UpperBodyMainUpdate,
// Player_CombatStateUpdate and both animation masks. Empty search, no
// geometry contacts, aim and trigger held, attack cleared between ticks.
// The three banks start from the same key 503. Native Q12 time adapter.
@Test func combatRepeatFreeShots() {
    for (weapon, expected) in [(Weapon.handgun,[96,148,200]), (.shotgun,[100,158,217]), (.rifle,[51,123,195])] {
        var f = RangeFixture(distance: 25)
        f.tap(.select(weapon))
        f.scene.key(.aim, down: true)
        f.scene.key(.attack, down: true)
        var shots: [Int] = []
        for tick in 1...225 {
            f.advance(1)
            if f.scene.sound == .attack(weapon) { shots.append(tick) }
        }
        #expect(shots == expected, "\(weapon)")
    }
}

// ae9ba34 EUR player_control.c 2750–3247, 6318–6467, weapon_anim_data.c
// rows 0–49. Flat floor, empty searches, Q12 dt 162, aim on updates 1–65.
// Controller supplies the tap or hold decision on updates 16 and 17.
// Sample the incoming key before attack audio and the advanced masks after.
private extension RangeFixture {
    mutating func meleePoll(_ tick: Int, _ weapon: Weapon, heavy: Bool = false,
                            repeatAt: Int? = nil, controls: Set<Control> = []) {
        if tick == 1 {
            tap(.select(weapon))
            scene.key(.aim, down: true)
        }
        if tick == 66 { scene.key(.aim, down: false) }
        if heavy {
            if tick == 13 { scene.key(.attack, down: true) }
            if tick == 17 { scene.key(.attack, down: false) }
        } else if tick == 15 || tick == repeatAt { tap(.attack) }
        scene.clearSounds()
        scene.tick(CombatStep(vCount: 625), player: &player, controls: controls,
                   running: false, collision: collision)
    }
}

@Test func combatMeleeActions() {
    // weapon, ready poll and key, lower entry key and exit poll,
    // tap / hold (first key, last key, sound poll, return to aim).
    typealias Swing = (first: Int, last: Int, sound: Int, end: Int)
    let cases: [(Weapon, Int, Int, Int, Int, Swing, Swing)] = [
        (.knife,   9,575,577,74, (613,629,23,44), (581,595,18,36)),
        (.hammer, 10,579,579,76, (637,659,28,49), (584,613,32,52)),
        (.axe,    13,577,577,74, (616,635,26,43), (579,598,26,43)),
        (.katana, 13,579,579,76, (615,625,18,34), (580,597,26,36))
    ]
    for (weapon, ready, key, reverse, end, tap, hold) in cases {
        for heavy in [false,true] {
            var f = RangeFixture(distance: 25)
            let row = heavy ? hold : tap
            var events = [Int]()
            for t in 1...end {
                f.meleePoll(t, weapon, heavy: heavy)
                let phase: CombatScene.Phase = switch t {
                case ..<ready: .raising
                case 16..<row.end: heavy ? .heavy : .swing
                case 66..<end: .lowering
                case end: .lowered
                default: .aiming
                }
                #expect(f.scene.phase == phase, "\(weapon) hold \(heavy) tick \(t)")
                let pose = f.scene.upper.frame
                if t == 2 { #expect(pose == 568) }
                if t == ready-1 || t == 16 || t == row.end || t == 66 { #expect(pose == key) }
                if t == 17 { #expect(pose == row.first) }
                if t == row.end-1 { #expect(pose == row.last) }
                if t == 67 { #expect(pose == reverse) }
                if t == end-1 { #expect(pose == 568) }
                if (17..<row.end).contains(t) { #expect(f.scene.track?.status == (heavy ? 59 : 63)) }
                for sound in f.scene.sounds where sound.sample == .attack(weapon) {
                    #expect(sound.gain == 128)
                    events.append(t)
                }
            }
            #expect(events == [row.sound])
        }
    }
}

@Test func combatMeleeChains() {
    // First/last in-range incoming key poll, transition, lower key at
    // transition, upper key, follow-up sound and both release ticks.
    let rows: [(Weapon, Int, Int, Int, Int, Int, Int, Int, Int)] = [
        (.knife,  18,27,28,619,596,31,53,44),
        (.hammer, 26,33,34,649,614,42,67,49),
        (.axe,    21,29,30,626,599,34,54,43),
        (.katana, 18,24,25,620,598,30,47,34)
    ]
    for (weapon, start, last, link, lower, upper, sound, release, single) in rows {
        // A button tap is sampled on the next poll and survives one
        // additional poll. At 17 the previous release still clears held
        // history (player_control.c 8641–8653), so that press is lost.
        for press in Set([17, 18, max(17,start-3), max(17,start-2), start-1, last-1, last, last+1]).sorted() {
            let accepted = press > 17 && press+2 >= start && press+1 <= last
            var f = RangeFixture(distance: 25)
            var events = [Int]()
            let end = accepted ? release : single
            for t in 1...end {
                f.meleePoll(t, weapon, repeatAt: press)
                for s in f.scene.sounds where s.sample == .attack(weapon) { events.append(t) }
                guard t >= 16 else { continue }
                if t == end { #expect(f.scene.phase == .aiming) }
                else if accepted && t >= link {
                    #expect(f.scene.phase == .followThrough, "\(weapon) press \(press), tick \(t)")
                    if t == link {
                        #expect(f.player.sample.frame == lower)
                        #expect(f.scene.upper.frame == upper)
                    }
                    if t == link+1 { #expect(f.player.sample.frame == f.scene.upper.frame) }
                } else { #expect(f.scene.phase == .swing) }
            }
            #expect(events.count == (accepted ? 2 : 1), "\(weapon) press \(press)")
            if accepted { #expect(events.last == sound) }
        }
    }
}

@Test func combatKatanaLunge() throws {
    // Controller output sampled after Player_PositionUpdate in native
    // Q12, empty lane with floor, no wall, yaw 0.
    let traces: [(Bool, Int?, [[Int]])] = [
        (false,nil, [[16,0,0],[17,19180,758],[18,17880,1465],[24,10080,4625],
                     [25,8780,4972],[26,7480,5267],[34,0,5973]]),
        (true,nil, [[25,0,0],[26,19180,758],[27,17880,1465],[35,7480,5267],
                    [36,6180,5511],[37,4229,5678],[43,0,5780]]),
        (false,20, [[24,10080,4625],[25,8780,4972],[26,19180,5730],
                    [27,17880,6437],[35,7480,10239],[43,0,10945]])
    ]
    for (heavy, second, rows) in traces {
        var f = RangeFixture(distance: 25, street: try combatStreet())
        f.player.place(at: .zero, facing: 0, collision: f.collision)
        for t in 1...rows.last![0] {
            f.meleePoll(t, .katana, heavy: heavy, repeatAt: second)
            if let row = rows.first(where: { $0[0] == t }) {
                #expect(f.player.motor?.speed == row[1], "tick \(t)")
                let travel = -f.player.position.z * 4096
                #expect(travel == Float(row[2]), "tick \(t) actual \(travel) expected \(row[2])")
            }
        }
    }
}

// ae9ba34 EUR weapon_data.c 29–56, Combat_AttackHitLineUpdate,
// Combat_MeleeHitCheck and the melee push in Combat_HitApply. One
// detected victim, clear ray, cylinder radius 512, native top/bottom
// -4608/-3584. Q12 yaw 0 pitch 1024. Sweep the origin from -3072 to
// 1024 in four steps. RNG reseeded to 1514 per case. Columns are ID,
// target Z, last reachable Z on a centred line, contact XZ, push XZ
// and randomized damage. The axe extends its box around a point.
@Test func combatMeleeSweeps() throws {
    let rows = [
        ( 0, 1023, 2150, -493, 1171, 0, 0, 536640),
        ( 4, 2867, 5427, -362, 3229, 1576, 3783, 1155840),
        ( 6, 2662, 5427, -345, 3041, 0, 0, 4128000),
        ( 7, 1638, 3174, -512, 1638, 0, 0, 990720),
        (10, 1433, 2560, -493, 1581, 0, 0, 495360),
        (14, 2867, 5427, -362, 3229, 1970, 4728, 1486080),
        (16, 2662, 5427, -345, 3041, 0, 0, 4128000),
        (17, 1638, 3174, -512, 1638, 0, 0, 1114560),
        (20, 1023, 2150, -493, 1171, 0, 0, 536640),
        (24, 2867, 5427, -362, 3229, 1576, 3783, 825600),
        (26, 2662, 5427, -345, 3041, 0, 0, 4128000),
        (27, 1638, 3174, -512, 1638, 0, 0, 660480),
    ]
    let open = RangeFixture(distance: 25).collision
    func scene(_ z: Int) -> CombatTrace {
        let body = BodyVolume(center: [0,1,-Float(z)/4096], bottom: 0.875, top: 1.125, radius: 0.125)
        return CombatTrace(bodies: [body], collision: open)
    }
    for (weapon, base) in [(Weapon.knife,0),(.hammer,4),(.katana,6),(.axe,7)] {
        let weaponData = try #require(weapon.melee)
        for (index, swing) in [weaponData.light, weaponData.heavy, weaponData.follow].enumerated() {
            let attack = swing.attack
            let id = base + 10 * index
            let (_, z, edge, x, point, px, pz, damage) = try #require(rows.first { $0.0 == id })
            #expect(attack.rawValue == id)
            let blood = weapon == .hammer ? (index == 1 ? 4 : 3) : 2
            #expect(attack.bloodSize == blood)
            var random = CombatRandom()
            #expect(random.damageQ12(attack.damage) == damage)
            let first = attack.window.lowerBound
            let last = attack.window.upperBound
            var sweep = MeleeSweep()
            func probe(_ key: Int, _ x: Float, _ z: Int) -> MeleeSweep.Impact? {
                sweep.advance(attack, offset: key, player: .zero,
                              hand: [x,1,0], tip: [x,1,-1], trace: scene(z))
            }
            #expect(probe(first-1, 0, z) == nil)
            #expect(probe(first, -0.75, z) == nil)
            let hit = try #require(probe(first+1, 0.25, z))
            #expect(hit.sample == 2 && hit.mask == 1)
            #expect(hit.contacts[0].point * 4096 == SIMD3<Float>(Float(x),4096,-Float(point)))
            #expect(hit.impulse * 4096 == SIMD3<Float>(Float(px),0,-Float(pz)))
            #expect(probe(first+2, 0, z) == nil)
            sweep = MeleeSweep()
            #expect(probe(last-1, 0, edge+1) == nil)
            #expect(probe(last, 0, edge) != nil)
            sweep = MeleeSweep()
            #expect(probe(last+1, 0, z) == nil)
        }
    }
}

// ae9ba34 EUR player_control.c 7891–7934, draw.c held item selection.
// Matrix products from the PAL HB_BASE parent table and HB_WEP1/2/3/9
// key bytes at the first audio update. No flex or world transform.
// Weapon, hold, second tap, poll, key, time fraction, hand and tip in Q8.
private func checkMeleeGrips(_ assets: CombatAssets) throws {
    let rows: [(Weapon, Bool, Int?, Int, Int, Int, SIMD3<Float>, SIMD3<Float>)] = [
        (.knife, false, nil, 23, 616, 3264, [37,-377,107], [57,-418,115]),
        (.knife, true , nil, 18, 581, 3240, [31,-260,18], [1,-281,82]),
        (.knife, false, 22 , 31, 597, 3680, [-65,-349,24], [-41,-382,7]),
        (.hammer, false, nil, 28, 644, 3404, [28,-433,44], [-15,-533,-141]),
        (.hammer, true , nil, 32, 597, 212, [0,-430,28], [-11,-420,-188]),
        (.hammer, false, 27 , 42, 619, 256, [-87,-414,52], [-68,-616,-20]),
        (.axe, false, nil, 26, 623, 488, [33,-388,101], [94,-512,93]),
        (.axe, true , nil, 26, 586, 488, [-12,-461,-2], [-111,-433,-111]),
        (.axe, false, 24 , 34, 601, 3472, [-100,-326,-21], [-138,-322,-167]),
        (.katana, false, nil, 18, 615, 2592, [3,-245,90], [-106,-205,53]),
        (.katana, true , nil, 26, 588, 3682, [29,-396,79], [97,-539,-7]),
        (.katana, false, 20 , 30, 601, 672, [84,-420,83], [4,-435,-76]),
    ]
    for (weapon, hold, second, tick, key, fraction, hand, tip) in rows {
        var f = RangeFixture(distance: 25)
        for t in 1...tick {
            f.meleePoll(t, weapon, heavy: hold, repeatAt: second)
        }
        let arm = assets[weapon]
        let pose = f.scene.upper
        #expect(pose.frame == key && pose.fraction * 4096 == Float(fraction))
        #expect(f.player.sample.frame == key && f.player.sample.fraction == pose.fraction)
        let reach = weapon == .knife && hold ? 2048 : nil
        let actual = arm.anchors(hero: assets.hero, locomotion: f.player.sample, upper: pose,
                                 position: .zero, heading: 0, pitch: 0, yaw: 0, reach: reach)
        let native = SIMD3<Float>(256,-256,-256)
        #expect(actual.hand * native == hand)
        #expect(actual.tip * native == tip)
        #expect(arm.model.name == String(describing: weapon).uppercased())
        #expect(arm.model.texturePath == (weapon == .katana ? "ITEM/KATANA.TIM" : "CHARA/HERO.TIM"))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatStreetMelee() throws {
    let url = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SH_DISC"]))
    let library = try Library(url: url)
    let assets = try CombatAssets(library)
    try checkMeleeGrips(assets)
    var world = try World(map: library.map(.opening, loadStory: false), combatAssets: assets)
    for (weapon, swing, impact) in [(Weapon.knife,1293,1297),(.hammer,1294,1296),
                                    (.axe,1295,1296),(.katana,1298,1297)] {
        var prior: [CombatSound]?
        for hz in [120,30] {
            world.combatKey(.select(weapon), down: true)
            world.combatKey(.aim, down: true)
            var sounds: [CombatSound] = []
            for t in 1...(hz*3/2) {
                if t == hz/2 + 1 {
                    world.combatKey(.attack, down: true)
                    world.combatKey(.attack, down: false)
                }
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                sounds += world.combat?.sounds ?? []
            }
            let status = try #require(world.combat?.status)
            #expect(status.weapon == weapon && status.rounds == nil && status.reserve == nil)
            #expect(CombatSound.Sample.impact(weapon).id == impact)
            #expect(sounds.filter { $0.sample.id == swing }.count == 1, "\(weapon) \(hz)")
            if let prior { #expect(prior == sounds) }
            prior = sounds
            world.reset()
            #expect(world.combat?.status.enemies == 2 && world.combat?.status.weapon == .handgun)
        }
    }
}

// ae9ba34 EUR player_control.c 4901–4935 and 8686–8711, plus both
// controllers and Player_PositionUpdate. Hold Z until poll 22 and
// walk from poll 16, or turn right for five polls. vCount 625.
@Test func combatMeleeStance() throws {
    let walk = [[16,0,0],[17,1951,77],[18,1951,154],[21,5734,611],[22,5734,837],[30,5734,2645]]
    let braced = [[16,0,0],[21,0,0],[22,0,0],[23,0,0],[24,0,0],[28,3902,385],[30,5734,837]]
    let cases: [(Weapon, [[Int]], Int, Int, Int)] = [
        (.knife,walk,2091,382,386), (.hammer,braced,3137,579,618),
        (.axe,walk,2614,480,502), (.katana,braced,2614,480,502)
    ]
    for (weapon, rows, pivot, at20, at21) in cases {
        for moving in [Control.forward,.right,.backward,.stepRight,.stepLeft] {
            var f = RangeFixture(distance: 25, street: try combatStreet())
            f.player.place(at: .zero, facing: 0, collision: f.collision)
            f.tap(.select(weapon))
            f.scene.key(.aim, down: true)
            for t in 1...30 {
                if t == 22 && moving == .forward { f.scene.key(.aim, down: false) }
                let buttons: Set<Control> = t < 16 || (moving == .right && t > 20) ? [] : [moving]
                f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: buttons,
                             running: false, collision: f.collision)
                let travel = -Int(f.player.position.z * 4096)
                if moving == .right {
                    if t == 16 || t == 20 { #expect(f.player.motor?.speed == pivot) }
                    if t == 20 || t == 21 {
                        #expect(f.player.motor?.yaw == 350)
                        #expect(travel == (t == 20 ? at20 : at21), "\(weapon) \(travel) at \(t)")
                    }
                } else if moving == .forward, let row = rows.first(where: { $0[0] == t }) {
                    #expect(f.player.motor?.speed == row[1])
                    #expect(travel == row[2], "\(weapon) \(travel) at \(t)")
                } else if moving == .backward && t == 21 {
                    #expect(travel == (weapon == .hammer || weapon == .katana ? 0 : -789))
                } else if moving == .stepRight || moving == .stepLeft {
                    let x = Int(f.player.position.x * 4096) * (moving == .stepLeft ? -1 : 1)
                    if weapon == .hammer || weapon == .katana {
                        #expect(x == 0)
                    } else if t == 22 || t == 23 || t == 24 {
                        #expect(x == [0,77,231][t-22])
                    }
                }
            }
        }
    }
}

// Practice shortcut. Keep aim held while changing from a locked
// firearm to each melee bank and back. Neither the old row nor the
// prior target should force a firearm-only status on the new bank.
@Test func combatMeleeSelection() {
    for weapon in [Weapon.knife, .hammer, .axe, .katana, .pipe] {
        var f = RangeFixture(distance: 6)
        f.scene.key(.aim, down: true)
        f.advance(100)
        #expect(f.scene.target == 0)
        f.tap(.select(weapon))
        f.advance(80)
        #expect(f.scene.status.weapon == weapon && f.scene.target == nil)
        #expect(f.scene.phase == .aiming && f.scene.track?.status == 57)
        f.tap(.select(.handgun))
        f.advance(90)
        #expect(f.scene.status.weapon == .handgun && f.scene.status.rounds == 15)
        #expect(f.scene.phase == .aiming && f.scene.target == 0)
    }
}

// ae9ba34 EUR player_control.c 2823–3090, 3626–3651, 3820–4164,
// 4907–4935, 5053–5141, 5464–5553, 7465–7468, 7958–7991
// and weapon_anim_data.c 132–149. vCount 625. Empty or retained
// aligned search, tap or hold starting on update 13. Static target
// for the timing oracle. The arena also supplies a moving Groaner.
@Test func combatBlasterActions() {
    for locked in [false,true] {
        for hold in [false,true] {
            var f = RangeFixture(distance: locked ? 6 : 25, health: 5000)
            f.scene.ammunition.unlimited = false
            f.tap(.select(.blaster))
            f.scene.key(.aim, down: true)
            let release = hold ? 62 : 29
            var events = [Int]()
            for t in 1...(release + 9) {
                if t == 11 { f.tap(.reload) }
                if t == 13 { f.scene.key(.attack, down: true) }
                if t == (hold ? 54 : 14) { f.scene.key(.attack, down: false) }
                if t == release { f.scene.key(.aim, down: false) }
                f.scene.clearSounds()
                f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: [], running: false, collision: f.collision)
                let key = f.scene.upper.frame
                let status = f.scene.status
                #expect(status.weapon == .blaster && status.rounds == nil && status.reserve == nil)
                #expect(!status.reloading && f.scene.ammunition[.blaster] == .init(loaded: 1, reserve: 0))
                #expect(f.scene.effects.flash == nil && !f.scene.effects.sprites.contains { $0.smoke })
                #expect((f.scene.effects.beam != nil) == (9..<release).contains(t), "locked \(locked) hold \(hold) poll \(t)")
                if t == 8 { #expect(key == 573) }
                if t == 9 { #expect(key == 574 && f.scene.phase == .raising) }
                if t == 10 { #expect(f.scene.phase == .aiming && f.scene.track?.status == (locked ? 65 : 57)) }
                if t == 14 { #expect(f.scene.track?.status == (locked ? 61 : 73) && key == (locked ? 575 : 574)) }
                if !hold && t == 23 { #expect(f.scene.track?.status == (locked ? 61 : 69)) }
                if t == release+1 { #expect(f.scene.track?.status == 67 && key == 574) }
                if t == release+8 { #expect(key == 568 && f.scene.phase == .lowering) }
                if t == release+9 { #expect(f.scene.phase == .lowered) }
                for sound in f.scene.sounds {
                    if sound.sample == .attack(.blaster) {
                        #expect(sound.sample.id == 1299 && sound.gain == 48 && sound.sample.trim == -40)
                        events.append(t)
                    }
                    #expect(sound.sample != .impact(.blaster))
                }
            }
            let shots = locked ? [15,24,33,42,51] : [17,25,34,43,52]
            #expect(events == (hold ? shots : [shots[0]]), "\(events)")
        }
    }
    for (mask, yaw, speed) in [(1,0,5734),(2,0,4710),(8,490,-2022),(9,370,5734),(10,3779,4710)] {
        var f = RangeFixture(distance: 25)
        f.tap(.select(.blaster))
        f.scene.key(.aim, down: true)
        for t in 1...19 {
            f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: t >= 13 ? motorControls(mask) : [],
                         running: false, collision: f.collision)
        }
        #expect(f.player.motor?.yaw == (2048 + yaw) & 4095)
        #expect(f.player.motor?.speed == speed)
    }
}

// ae9ba34 EUR combat.c 461–606, 1264–1292, 1299–1305 and
// 1406–1421. Single detected target. Seed 17 uses darkness,
// fallen flag, 2 m and two seconds of aim. Seed 1514 uses daylight,
// 8 m and no prior aim. Miss still consumes the first three draws.
@Test func combatBlasterShot() throws {
    let arena = RangeFixture(distance: 6).collision
    let ray = GunRay(origin: [0,0.5,0], yaw: 0, pitch: 1024)
    let gun = try #require(Weapon.blaster.gun)
    #expect(gun.row == 35 && gun.range == 15 && gun.inaccuracy == 0 && gun.pellets == 1)
    #expect(gun.bloodSize == 2 && gun.shock == 0)
    for (seed, list, miss, hit, green) in [
        (UInt32(1514), [185950,557850,1804410], UInt32(2009435163), UInt32(3052196542), UInt32(1778080517)),
        (UInt32(17), [187950,563850,1705409], UInt32(1973856974), UInt32(1276228565), UInt32(3066622768))
    ] {
        let dark = seed == 17
        for color in BlasterColor.allCases {
            for z: Float in [dark ? 2 : 8, 16] {
                let body = BodyVolume(center: [0,0.5,-z], bottom: 0, top: 1, radius: 0.4)
                let trace = CombatTrace(bodies: [body], collision: arena)
                let victim = ShotTarget(deltaQ12: [0,0,Int(z * 4096)], fallen: dark)
                var stream = CombatRandom(seed: seed, recording: true)
                var impacts = [Int]()
                let hits = stream.fire(weapon: .blaster, ray: ray, aimTime: dark ? 8192 : 0,
                                       target: victim, trace: trace, dark: dark, blaster: color) { i,_,_ in
                    impacts.append(i)
                }
                if z == 16 {
                    #expect(stream.seed == miss && hits.isEmpty && impacts.isEmpty)
                } else {
                    #expect(hits.count == 1 && impacts == [0])
                    #expect(hits.first?.damage == list[color.rawValue] && hits.first?.impulse == .zero)
                    #expect(stream.seed == (color == .green ? green : hit))
                    let expected: [CombatRandom.Caller] = color == .green
                        ? [.spread,.radius,.angle,.blaster,.damage] : [.spread,.radius,.angle,.damage]
                    #expect(stream.draws?.map(\.caller) == expected)
                }
            }
        }
    }
}

// ae9ba34 EUR player_control.c 3913–4077 and weapon_anim_data.c.
// A changed target already in line enters the attack on key 574.
// The hit callback waits for the update after the blend to 575.
@Test func combatBlasterSwitch() {
    for extra in [false,true] {
        var change = AimSwitch(body: 0, aim: 0, weapon: .blaster, throughAttack: true)
        change.step(target: 0, extra: extra, delta: 0)
        #expect(change.stage == .turning && change.key == 574)
        change.step(target: 0, extra: extra, delta: 162)
        #expect(change.stage == .attack && change.key == 574 && change.track.status == 59)
        change.step(target: 0, extra: extra, delta: 162)
        #expect(change.stage == .attack && change.key == 575 && change.track.status == 61)
        change.step(target: 0, extra: extra, delta: 162)
        #expect(change.stage == .fire)
        var lost = AimSwitch(body: 0, aim: 0, weapon: .blaster, throughAttack: false)
        lost.step(target: nil, extra: extra, delta: 162)
        #expect(lost.stage == .lost)
    }
}

// ae9ba34 EUR Particle_HyperBlasterBeamDraw, lines 4012–4246. Range 15,
// endpoints from Ray_GeomAndCharaTraceGet. A full segment is 15/16 m,
// but the contact counter increments at whole metres. Q8 ray inputs.
@Test func combatBlasterBeam() throws {
    let arena = RangeFixture(distance: 25).collision
    func beam(_ d: Float? = nil, wall: TownCollision? = nil, yaw: Int = 0, pitch: Int = 1024) -> BlasterBeam {
        let bodies = d.map { [BodyVolume(center: [0,1,-$0-0.25], bottom: 0, top: 2, radius: 0.25)] } ?? []
        return BlasterBeam(muzzle: [0,1,0], player: .zero, yaw: yaw, pitch: pitch, color: .yellow,
                           trace: CombatTrace(bodies: bodies, collision: wall ?? arena))
    }
    let empty = beam()
    #expect(empty.count == 16 && empty.contact == nil && empty.color == .yellow)
    #expect(empty.point(0) == [0,1,0] && empty.point(1) == [0,1,-0.9375])
    #expect(empty.point(16) == [0,1,-15])
    #expect(beam(yaw: 210, pitch: 1235).vector == [18443,-19545,55244])
    // Collision_HitAlphaGet produces Q12 1091...1094. A mathematical
    // entry at 4 m lands one Q8 unit short after multiplying by 3840.
    for (entry, contact, count) in [(1023,1022,4),(1024,1023,4),(1025,1024,5),(1026,1025,5)] {
        let hit = beam(Float(entry)/256)
        #expect(hit.contact == .actor(0) && hit.count == count)
        #expect(hit.point(count) == [0,1,-Float(contact)/256])
        if count == 5 { #expect(hit.point(4) == [0,1,-3.75]) }
    }
    let wall = try combatStreet(walls: [StreetBarrier(start: [-3,-2], end: [3,-2], radius: 0, height: 2)])
    let blocked = beam(4, wall: wall)
    guard case .street = blocked.contact else { Issue.record("Ray passed through the wall"); return }
    #expect(blocked.count == 3 && blocked.point(3) == [0,1,-2])
    #expect(beam(1, wall: wall).contact == .actor(0))
}

// PAL HB_WEP53.ANM, joint 10 and (0,-39,87) in Q8. Independent
// fixed-point skeleton sample at the aiming key and an interpolated
// recoil pose. The two display rates use the same 120 Hz simulation.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatStreetBlaster() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let assets = try CombatAssets(disc)
    for (sample, pitch, hand, tip) in [
        (PoseSample(frame: 574), 0, SIMD3<Float>(16,-353,55), SIMD3<Float>(16,-370,145)),
        (PoseSample(frame: 575, next: 576, fraction: 3240/4096), 211, [5,-373,46], [-3,-408,130])
    ] {
        let grip = assets[.blaster].anchors(hero: assets.hero, locomotion: sample, upper: sample, position: .zero,
                                           heading: 0, pitch: Float(pitch) * .pi / 2048, yaw: 0)
        #expect(grip.hand * [256,-256,-256] == hand)
        #expect(grip.tip * [256,-256,-256] == tip)
    }
    var world = World(map: try disc.map(.opening, loadStory: false), combatAssets: assets)
    world.setUnlimitedAmmunition(false)
    for color in BlasterColor.allCases {
        var prior: [CombatSound]?
        world.reset(combatRules: CombatRules(blasterColor: color))
        for hz in [120,30] {
            world.combatKey(.select(.blaster), down: true)
            world.combatKey(.aim, down: true)
            world.combatKey(.attack, down: true)
            var sounds: [CombatSound] = []
            var seen = false
            for _ in 1...hz {
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                sounds += world.combat?.sounds ?? []
                if let beam = world.combat?.effects.beam {
                    #expect(beam.color == color)
                    if case .actor = beam.contact { seen = true }
                }
            }
            let status = try #require(world.combat?.status)
            #expect(seen && status.weapon == .blaster && status.rounds == nil && status.reserve == nil)
            #expect(sounds.contains { $0.sample == .attack(.blaster) })
            #expect(!sounds.contains { $0.sample == .impact(.blaster) })
            if color == .green { #expect(status.enemies < 2) }
            if let prior { #expect(prior == sounds) }
            prior = sounds
            world.reset()
            #expect(world.combat?.status.enemies == 2 && world.combat?.status.weapon == .handgun)
            #expect(world.combat?.rules.blasterColor == color && world.combat?.effects.beam == nil)
        }
    }
}

// Practice shortcuts may change weapons while an input is still down.
// The new bank must be selected for both body masks on that same tick.
@Test func combatBlasterSelection() {
    for old in Weapon.allCases where old != .blaster {
        var f = RangeFixture(distance: 25)
        f.tap(.select(old))
        f.scene.key(.aim, down: true)
        f.advance(old.isGasPowered ? 140 : 100)
        #expect(f.scene.weapon == old && f.scene.phase == .aiming)
        f.tap(.select(.blaster))
        for _ in 0..<90 {
            let last = f.player
            f.advance(1)
            if f.scene.weapon == .blaster {
                let pose = f.player.sample
                #expect(pose.frame <= 579 && pose.next <= 579)
                let render = f.player.interpolated(from: last, fraction: 0.5, step: 1.0/120).sample
                #expect(render.frame <= 579 && render.next <= 579)
                if let upper = f.scene.torsoPose {
                    #expect(upper.frame <= 579 && upper.next <= 579)
                }
            }
        }
        #expect(f.scene.weapon == .blaster && f.scene.phase == .aiming && f.scene.effects.beam != nil)
        f.tap(.select(old))
        f.advance(old.isGasPowered ? 140 : 100)
        #expect(f.scene.weapon == old && f.scene.phase == .aiming && f.scene.effects.beam == nil)
    }
}

// ae9ba34 EUR player_control.c 1329–1340, 3596–3623, 3778–3850,
// 4731–4746, 8359–8371 and weapon_anim_data.c 50–77. Isolated
// player controllers followed by Anim_BlendLinear / PlayOnce /
// PlayLoop, no target. vCount 625 gives delta 162. Sound commands
// are recorded before advancing the upper key. Keep the 60 s clock
// running through release. The second raise must not replenish it.
@Test func combatGasPower() {
    for w in [Weapon.chainsaw, .drill] {
        let saw = w == .chainsaw
        let start = saw ? 12 : 16, ready = saw ? 29 : 25
        let idle = saw ? 41 : 43, warm = saw ? 59 : 58
        var f = RangeFixture(distance: 25)
        f.tap(.select(w))
        f.scene.key(.aim, down: true)
        for t in 1...61 {
            if t == 31 { f.scene.key(.aim, down: false) }
            if t == 45 { f.scene.key(.aim, down: true) }
            f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: [], running: false, collision: f.collision)
            let power = f.scene.gas
            #expect(power.remaining == (t < start ? 0 : 245760 - (t-start) * 162))
            #expect(power.cutting == (t >= start))
            #expect(f.scene.status.rounds == nil && f.scene.status.reserve == nil)
            if t == start - 1 { #expect(f.scene.upper.frame == (saw ? 573 : 577)) }
            if t == start { #expect(f.scene.noise == 64 && power.engine == 1179648) }
            if t == start + 1 { #expect(f.scene.noise == 32 && power.drill == (saw ? 0 : 1179648)) }
            if t == ready-1 || t == warm-1 { #expect(f.scene.phase == .raising) }
            if t == ready { #expect(f.scene.phase == .aiming && f.scene.upper.frame == 583) }
            if t == ready+1 || t == warm+1 {
                #expect(f.scene.track?.status == 69 && f.scene.upper.frame == (saw ? 650 : 637))
            }
            if t == 31 { #expect(f.scene.phase == .lowering) }
            if t == 32 { #expect(f.scene.track?.status == 65 && f.scene.upper.frame == (saw ? 649 : 636)) }
            if t == idle-1 { #expect(f.scene.phase == .lowering && f.scene.upper.frame == (saw ? 638 : 626)) }
            if t == idle || t == 44 { #expect(f.scene.phase == .lowered) }
            if t == 46 { #expect(f.scene.track?.status == 67 && f.scene.upper.frame == (saw ? 638 : 626)) }
            if t == warm { #expect(f.scene.phase == .aiming && f.scene.upper.frame == (saw ? 649 : 636)) }
        }
        f.tap(.select(.handgun))
        f.advance(1)
        #expect(f.scene.weapon == .handgun && !f.scene.gas.powered && f.scene.gas.engine == 0)
    }
}

// ae9ba34 EUR Player_CombatAnimUpdate 2759–2880, 2987–3062,
// 3110–3157 and 3201–3242. Attack pulse at 36, plus 51 for the
// follow-up. Hold starts at 36. Drill direction sampled from the
// incoming controller before masking movement, 8686–8711. Lower and
// upper outputs are [poll, L status/key/fraction, U status/key/fraction,
// attack ID]. No level geometry, no target or damage callbacks.
@Test func combatGasActions() {
    func replay(_ weapon: Weapon, _ rows: [[Int]], direction: Set<Control> = [],
                hold: Bool = false, combo: Bool = false, line: SourceLocation = #_sourceLocation) {
        var f = RangeFixture(distance: 25)
        f.tap(.select(weapon))
        f.scene.key(.aim, down: true)
        for t in 1...(rows.last?[0] ?? 1) {
            if t == (hold ? 33 : 35) || (combo && t == 50) { f.scene.key(.attack, down: true) }
            if t == (hold ? 44 : 36) || (combo && t == 51) { f.scene.key(.attack, down: false) }
            let input: Set<Control> = (34..<42).contains(t) ? direction : []
            f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: input, running: false, collision: f.collision)
            if weapon == .drill { #expect(f.player.motor?.speed == 0 && f.scene.gasAttack?.rawValue == 2) }
            guard let row = rows.first(where: { $0[0] == t }), let lower = f.player.motor?.legs else { continue }
            let upper = f.scene.upper
            let inputs = [t,lower.status,lower.key,lower.time & 4095, f.scene.track?.status ?? -1,
                          upper.frame,Int(upper.fraction * 4096), f.scene.gasAttack?.rawValue ?? -1]
            #expect(inputs == row, "\(weapon) \(direction) at \(t)", sourceLocation: line)
        }
    }

    replay(.chainsaw, [
            [35,57,583,0,69,653,3912,5],
            [36,57,583,0,69,654,3056,5],
            [37,63,619,0,63,619,0,5],
            [38,63,619,2268,63,619,2268,5],
            [69,63,636,2944,63,636,2944,5],
            [70,63,637,0,63,637,0,5],
            [71,63,637,0,57,583,0,5],
            [72,63,637,0,69,650,0,5],
            [73,63,637,0,69,650,3240,5],
    ])
    replay(.chainsaw, [
            [35,57,583,0,69,653,3912,5],
            [36,57,583,0,69,654,3056,5],
            [37,59,584,0,59,584,0,15],
            [38,59,584,2592,59,584,2592,15],
            [65,59,601,2944,59,601,2944,15],
            [66,59,602,0,59,602,0,15],
            [67,59,602,0,57,583,0,5],
            [68,59,602,0,69,650,0,5],
            [69,59,602,0,69,650,3240,5],
    ], hold: true)
    replay(.chainsaw, [
            [50,63,626,812,63,626,812,5],
            [51,63,626,3080,63,626,3080,5],
            [57,63,630,304,63,630,304,5],
            [58,63,630,2572,61,603,0,25],
            [59,61,603,2268,61,603,2268,25],
            [60,61,604,440,61,604,440,25],
            [86,61,618,0,61,618,0,25],
            [87,61,618,0,57,583,0,5],
            [88,61,618,0,69,650,0,5],
    ], combo: true)
    replay(.drill, [
            [35,57,583,0,69,637,2224,2],
            [36,57,583,0,69,638,2016,2],
            [37,59,584,0,59,584,0,2],
            [38,59,584,3888,59,584,3888,2],
            [50,59,596,1392,59,596,1392,2],
            [51,59,597,0,59,597,0,2],
            [52,59,597,0,57,583,0,2],
            [53,59,597,0,69,637,0,2],
            [54,59,597,0,69,637,3888,2],
    ])
    replay(.drill, [
            [35,57,583,0,69,637,2224,2],
            [36,57,583,0,69,638,2016,2],
            [37,61,598,0,61,598,0,2],
            [41,61,601,672,61,601,672,2],
            [42,61,601,3912,61,601,3912,2],
            [54,61,611,0,61,611,0,2],
            [55,61,611,0,57,583,0,2],
            [56,61,611,0,69,637,0,2],
    ], direction: [.forward])
    replay(.drill, [
            [35,57,583,0,69,637,2224,2],
            [36,57,583,0,69,638,2016,2],
            [37,63,612,0,63,612,0,2],
            [41,63,615,1968,63,615,1968,2],
            [42,63,616,1436,63,616,1436,2],
            [52,63,625,0,63,625,0,2],
            [53,63,625,0,57,583,0,2],
            [54,63,625,0,69,637,0,2],
    ], direction: [.backward])
}

// ae9ba34 EUR combat.c 209–279, 300–420, 640–789, 862–967,
// 1240–1262, 1291–1292, 1323–1425 and 1531–1904. Isolated
// Combat_AttackUpdate. Level 288 in Q12, 1 m high hand, yaw 0,
// pitch 1024. Two alerted overlapping cylinders at mid-reach. The
// geometry stub is clear and the blood callback only counts events.
// Initialize the RNG to 1514 for each independent update.
@Test func combatGasSlash() throws {
    let arena = RangeFixture(distance: 25).collision
    let saw = MeleeWeapon.chainsaw
    let light = saw.light.attack
    func contacts(_ attack: MeleeSweep.Attack, _ t: Int, after: Int? = nil, left: Int = 0, right: Int = 0,
                  powered: Bool = true, count: Int = 1, obstacle: TownCollision? = nil) throws -> [Int] {
        let middle = (attack.range.lowerBound + attack.range.upperBound) / 2
        let body = BodyVolume(center: [0,1,-Float(middle)/4096], bottom: 0.875, top: 1.125, radius: 0.125)
        let trace = CombatTrace(bodies: Array(repeating: body, count: count), collision: obstacle ?? arena)
        var loop = GasSlash()
        func tick(_ x: Int, _ time: Int) -> GasSlash.Result? {
            let hand: SIMD3<Float> = [Float(x) / 4096, 1, 0]
            return loop.advance(attack, powered: powered, time: time, player: .zero, hand: hand,
                                tip: hand + [0,0,-1], trace: trace)
        }
        if let after { _ = tick(left, after) }
        let result = try #require(tick(right,t))
        var random = CombatRandom(seed: 1514)
        var blood = 0
        var totals = [0,0]
        var push = SIMD3<Float>.zero
        var samples = [Int]()
        for step in result.hits {
            samples.append(step.sample)
            #expect(step.contacts.map(\.index) == Array(0..<count))
            for contact in step.contacts {
                let amount = result.roll(aware: true, random: &random)
                if amount != 0 || result.shock != 0 { blood += 1 }
                totals[contact.index] += amount
                if contact.index == 0 { push += step.impulse }
            }
        }
        #expect(samples == (obstacle != nil ? [] : left == 0 ? [1,2,3,4] : [2,3,4]))
        return [result.scale,loop.finished ? -1 : 3,loop.checked,blood,totals[0],Int(push.x*4096),
                Int(-push.z*4096),totals[1],Int(random.seed)]
    }
    #expect(try contacts(.drill,4096,count: 2) == [78,3,4096,8,62466,0,312,57329,2987664082])
    #expect(try contacts(light,4096,count: 2) == [56,3,4096,8,44847,0,56,41159,2987664082])
    #expect(try contacts(saw.heavy.attack,4096,count: 2) == [68,3,4096,8,54457,0,68,49979,2987664082])
    #expect(try contacts(saw.follow.attack,4096,count: 2) == [56,3,4096,8,44847,0,56,41159,2987664082])
    // Engine off: the original whole-key comparison reads a Q12
    // value. It still applies scaled shock and consumes all four rolls.
    #expect(try contacts(light,28672,after: 24576,powered: false) == [204,3,28672,4,0,0,204,0,3052196542])
    #expect(try contacts(light,28672,after: 24576) == [56,3,28672,4,43065,0,56,0,3052196542])
    #expect(try contacts(light,69632,after: 65536) == [56,3,69632,4,43065,0,56,0,3052196542])
    for end in [73728,77824] {
        #expect(try contacts(light,end,after: 65536) == [113,-1,65536,4,86899,0,112,0,3052196542])
    }
    #expect(try contacts(light,2268,after: 0,left: -3072,right: 1024) == [31,3,2268,3,18210,11,15,0,2009435163])
    #expect(try contacts(light,1620,after: 16384) == [0,3,1620,0,0,0,0,0,3052196542])
    #expect(try contacts(.drill,61440) == [1024,-1,0,4,787500,0,4096,0,3052196542])
    #expect(try contacts(light,61440) == [853,3,61440,4,655991,0,852,0,3052196542])
    let wall = try combatStreet(walls: [StreetBarrier(start: [-2,-0.25], end: [2,-0.25], radius: 0, height: 2)])
    #expect(try contacts(light,4096,obstacle: wall) == [56,3,4096,0,0,0,0,0,1514])
}

// ae9ba34 EUR gas commands in items/utils.c 262–384, combat.c
// 969–1110. Direct calls with Q12 162. Attribute writes and stops
// replace the SPU. UpdateAttribs keeps an inaudible contact alive for
// another 12 updates while the Q12 level drops from unity to zero.
@Test func combatGasLevels() {
    var gas = GasWeapon()
    gas.start(.drill)
    #expect(gas.remaining == 245760 && gas.engine == 1179648 && gas.drill == 0)
    gas.advance(0, weapon: .drill, attackID: 2)
    #expect(gas.remaining == 245760 && gas.drill == 0)
    gas.advance(162, weapon: .drill, attackID: 2)
    var interrupted = gas
    interrupted.interrupt()
    #expect(interrupted.remaining == 0 && interrupted.engine == 0 && interrupted.drill == 1179648)
    interrupted.advance(162, weapon: .drill, attackID: 2)
    #expect(interrupted.drill == 1171456 && interrupted.pitch == -2)
    gas.finishStart()
    gas.interrupt()
    #expect(gas.engine == 1179648 && gas.drill == 1179648 && gas.remaining == 245598)
    gas.touch()
    #expect(GasWeapon.gain(gas.contact) == 128 && gas.contact == 1572864)
    for t in 1...19 {
        gas.advance(162, weapon: .drill, attackID: 2)
        if t == 1 { #expect(gas.contact == 1489920) }
        if t == 6 { #expect(gas.contact == 1075200 && GasWeapon.gain(gas.contact) == 6) }
        if t == 7 { #expect(gas.contact == 992256 && GasWeapon.gain(gas.contact) == 0) }
        if t == 18 { #expect(gas.contact == 79872) }
        if t == 19 { #expect(gas.contact == 0) }
    }
    for _ in 21...1517 { gas.advance(162, weapon: .drill, attackID: 2) }
    #expect(gas.remaining == 6 && gas.cutting)
    for t in 1...16 {
        gas.advance(162, weapon: .drill, attackID: 2)
        #expect(!gas.powered && !gas.cutting)
        if t == 1 { #expect(gas.drill == 1171456 && gas.pitch == -2) }
        if t == 15 { #expect(gas.drill == 1056768 && gas.pitch == -30) }
        if t == 16 { #expect(gas.drill == 0 && gas.pitch == 0) }
    }
    gas.start(.chainsaw)
    gas.interrupt()
    gas.touch()
    for id in [15,25] { gas.advance(162, weapon: .chainsaw, attackID: id) }
    #expect(gas.remaining == 245436 && gas.cutting && gas.contact == 1572864)
    gas.advance(162, weapon: .chainsaw, attackID: 5)
    #expect(gas.contact == 1489920 && gas.drill == 0)
}

// ae9ba34 EUR Player_LowerBodyUpdate 4909–4929 and 6385–6509.
// Forward on 34...58, tap on 36, no turning. The torso stays in the
// attack as Harry coasts to a walking key then returns to stance.
@Test func combatChainsawWalk() throws {
    let rows = [
            [33,57,583,69,652,0,0],
            [34,57,583,69,653,0,0],
            [35,5,1,69,653,1951,77],
            [36,5,1,69,654,1951,154],
            [37,5,2,63,619,1951,231],
            [42,5,7,63,621,5734,1289],
            [59,5,21,63,631,5734,5131],
            [60,5,22,63,631,5734,5357],
            [61,63,619,63,632,3783,5506],
            [62,63,619,63,632,1832,5578],
            [70,63,623,63,637,0,5578],
            [71,63,624,57,583,0,5578],
            [72,63,625,69,650,0,5578],
    ]
    var f = RangeFixture(distance: 25, street: try combatStreet())
    f.player.place(at: .zero, facing: 0, collision: f.collision)
    f.tap(.select(.chainsaw))
    f.scene.key(.aim, down: true)
    for t in 1...72 {
        if t == 35 { f.scene.key(.attack, down: true) }
        if t == 36 { f.scene.key(.attack, down: false) }
        f.scene.tick(CombatStep(vCount: 625), player: &f.player, controls: (34...58).contains(t) ? [.forward] : [],
                     running: false, collision: f.collision)
        guard let row = rows.first(where: { $0[0] == t }), let motor = f.player.motor else { continue }
        let state = [t,motor.legs.status,motor.legs.key,f.scene.track?.status ?? -1,f.scene.upper.frame,
                     motor.speed,Int(-f.player.position.z*4096)]
        #expect(state == row)
    }
}

// ae9ba34 EUR combat.c 969–1110 and sd_dat.c 836–839. Listener
// at the actor. Sfx_DistanceAttenuatedVolumeGet doubles the Q8
// gain at that point. Contact's VAB level is 77, the motors 127.
@Test func combatGasVoices() {
    var gas = GasWeapon()
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    func voices(_ weapon: Weapon = .drill) -> [GasVoice] {
        gas.voices(weapon, player: .zero, camera: camera)
    }
    #expect(voices().isEmpty)
    gas.start(.drill)
    #expect(voices().map(\.channel.rawValue) == [1302])
    gas.advance(162, weapon: .drill, attackID: 2)
    let interrupted = gas
    gas.touch()
    #expect(voices().map(\.channel.rawValue) == [1302,1303,1300])
    #expect(voices().map(\.mix.left) == [32,32,77])
    for t in 1...19 {
        gas.advance(162, weapon: .drill, attackID: 2)
        #expect(voices().count == (t < 19 ? 3 : 2))
        if t == 1 { #expect(voices().last?.mix.right == 65) }
        if t >= 7 && t < 19 { #expect(voices().last?.mix.left == 0) }
    }
    gas = interrupted
    gas.interrupt()
    gas.advance(162, weapon: .drill, attackID: 2)
    #expect(voices().map(\.channel) == [.drill])
    #expect(voices().first?.rate(sampleRate: 13491) == Float(1249)/1253)
    for _ in 2...16 { gas.advance(162, weapon: .drill, attackID: 2) }
    #expect(voices().isEmpty)
    gas.start(.chainsaw)
    gas.touch()
    #expect(voices(.chainsaw).map(\.channel.rawValue) == [1301,1300])
    gas = GasWeapon()
    #expect(voices(.chainsaw).isEmpty)
}

// SLES-01514 integration. These Q8 positions are computed independently
// from HB_BASE and HB_WEP6/8 using the EUR hierarchy and offsets at
// player_control.c 7891–7934. The street replay compares scheduling only.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatStreetGas() throws {
    let url = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SH_DISC"]))
    let library = try Library(url: url)
    let assets = try CombatAssets(library)
    let anchors: [(Weapon, Int, SIMD3<Float>, SIMD3<Float>)] = [
        (.chainsaw,573,[16,-287,68],[-148,-360,236]),
        (.chainsaw,599,[21,-242,-21],[-14,-196,218]),
        (.drill,577,[39,-281,-70],[30,-311,104]),
        (.drill,603,[11,-332,31],[3,-472,142])
    ]
    for (weapon, key, hand, tip) in anchors {
        let arm = assets[weapon]
        let name = weapon == .drill ? "DRILL" : "CSAW"
        #expect(arm.model.name == name && arm.model.texturePath == "ITEM/\(name).TIM")
        let pose = PoseSample(frame: key)
        let actual = arm.anchors(hero: assets.hero, locomotion: pose, upper: pose,
                                 position: .zero, heading: 0, pitch: 0, yaw: 0)
        let native = SIMD3<Float>(256,-256,-256)
        #expect(actual.hand * native == hand && actual.tip * native == tip)
    }
    var world = try World(map: library.map(.opening, loadStory: false), combatAssets: assets)
    // Shared smoke draws alter the attack jump timing. With the
    // same input schedule the downward thrust passes under the first
    // Groaner. Keep both paths as integration regressions.
    let runs: [(Weapon, Set<Control>)] = [(.chainsaw,[]),(.drill,[]),(.drill,[.forward]),(.drill,[.backward])]
    for (weapon, direction) in runs {
        var prior: [[Int]]?
        for hz in [120,30] {
            var frames: [[Int]] = []
            var channels: Set<GasVoice.Channel> = []
            var attacks: Set<Int> = []
            var hit = false
            var hasSmoke = false
            var hasBlood = false
            let health = try #require(world.combat).dogs.map(\.healthQ12)
            world.combatKey(.select(weapon), down: true)
            world.combatKey(.aim, down: true)
            for i in 0..<(hz*5) {
                if i == hz*3/2 { world.combatKey(.attack, down: true) }
                let buttons: Set<Control> = i >= hz*3/2 ? direction : []
                world.advance(seconds: 1.0 / Double(hz), controls: buttons, running: false)
                guard let scene = world.combat else { break }
                if let attack = scene.gasAttack { attacks.insert(attack.rawValue) }
                channels.formUnion(scene.gasVoices.map(\.channel))
                hit = hit || scene.status.hit
                hasSmoke = hasSmoke || scene.effects.sprites.contains { $0.smoke }
                hasBlood = hasBlood || scene.effects.sprites.contains { !$0.smoke }
                #expect(scene.effects.flash == nil)
                if (i+1).isMultiple(of: hz/30) {
                    frames.append([scene.upper.frame,scene.gas.remaining,scene.gas.contact,scene.hp,
                                   scene.effects.starterCord == nil ? 0 : 1,scene.effects.activeCount] +
                                  scene.dogs.map(\.healthQ12))
                }
            }
            #expect(world.combat?.status.weapon == weapon)
            #expect(world.combat?.status.rounds == nil && world.combat?.status.reserve == nil)
            #expect(attacks == (weapon == .drill ? [2] : [5,15]))
            #expect(channels.contains(weapon == .drill ? .drill : .saw))
            #expect(channels.contains(.pull) == (weapon == .drill))
            #expect(hasSmoke)
            let remaining = try #require(world.combat).dogs.map(\.healthQ12)
            #expect(remaining.count == 2)
            if direction.contains(.backward) {
                #expect(health == remaining)
                #expect(!hit && !channels.contains(.contact))
                #expect((world.combat?.hp ?? 100) < 100)
            } else {
                #expect(hit && channels.contains(.contact) && hasBlood, "\(weapon) \(hz) \(direction)")
                #expect(zip(health, remaining).allSatisfy { $0 > $1 })
            }
            if let prior { #expect(prior == frames) }
            prior = frames
            // The arena waits for the current attack or hit reaction
            // to finish. Changing equipment must release all loops on
            // the first tick with the new weapon, with no trailing cue.
            world.combatKey(.attack, down: false)
            world.combatKey(.aim, down: false)
            for _ in 0..<(hz*2) {
                if world.combat?.reacting == false { world.combatKey(.select(.handgun), down: true) }
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                if world.combat?.weapon == .handgun { break }
            }
            #expect(world.combat?.weapon == .handgun && world.combat?.status.powerSeconds == nil)
            #expect(world.combat?.gasVoices.isEmpty == true)
            world.reset()
            #expect(world.combat?.weapon == .handgun && world.combat?.gasVoices.isEmpty == true)
        }
    }
}

// ae9ba34 EUR. The Q12 timer is set after the start tick. At 1517
// subsequent updates of 162 there are six units left. Isolated
// Player_CombatAnimUpdate with the last decrement applied before
// the controller holds both cold rows on key 568, fraction zero.
@Test func combatGasExpiry() throws {
    let floor = try combatStreet()
    for weapon in [Weapon.chainsaw, .drill] {
        let start = weapon == .chainsaw ? 12 : 16
        var scene = CombatScene(collision: floor, rig: RangeFixture.rig(), spawns: [])
        var player = TownPlayer(collision: floor)
        player.place(at: .zero, facing: 0, collision: floor)
        scene.key(.select(weapon), down: true)
        scene.key(.aim, down: true)
        for t in (1-start)...1533 {
            scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: floor)
            if t == 0 { #expect(scene.status.powerSeconds == 60) }
            if t == 1517 {
                #expect(scene.status.powerSeconds == 1 && scene.gas.remaining == 6)
                #expect(scene.track?.status == 69 && scene.gas.cutting)
            }
            if t >= 1518 {
                #expect(scene.gas.remaining == 0 && !scene.gas.cutting)
                #expect(scene.track?.status == 57 && scene.upper.frame == 568 && scene.upper.fraction == 0)
                #expect(scene.gasVoices.isEmpty == (weapon == .chainsaw || t == 1533))
            }
        }
        scene.key(.aim, down: false)
        scene.tick(CombatStep(vCount: 625), player: &player, controls: [], running: false, collision: floor)
        #expect(scene.phase == .lowering)
    }
}

// World copies are independent replays. In particular, a later
// equipment change must not mutate an earlier saved state.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatWorldSnapshots() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    var world = try World(map: disc.map(.opening, loadStory: false), combatAssets: CombatAssets(disc))
    let start = world
    world.combatKey(.select(.drill), down: true)
    world.combatKey(.aim, down: true)
    for _ in 1...30 { world.advance(seconds: 1.0/30, controls: [], running: false) }
    var branch = world
    let snapshot = try #require(world.combat)
    #expect(snapshot.gas.powered && !snapshot.gasVoices.isEmpty)
    #expect(start.combat?.weapon == .handgun && start.combat?.gasVoices.isEmpty == true)
    branch.setUnlimitedAmmunition(false)
    branch.stopCombatInput()
    branch.combatKey(.select(.handgun), down: true)
    for _ in 1...30 { branch.advance(seconds: 1.0/30, controls: [], running: false) }
    #expect(branch.combat?.weapon == .handgun && branch.combat?.gasVoices.isEmpty == true)
    #expect(world.combat?.status == snapshot.status && world.combat?.gasVoices == snapshot.gasVoices)
    #expect(world.combat?.ammunition.unlimited == true && branch.combat?.ammunition.unlimited == false)
    #expect(world.combat?.dogs.map(\.position) == snapshot.dogs.map(\.position))
    world.reset()
    #expect(start.combat?.status == world.combat?.status && branch.combat?.ammunition.unlimited == false)
}

// ae9ba34 EUR Player_CombatUpdate 7817–7826, 7996–8028. Isolated
// func_8006342C + 80063A50 from env_effects.c, pre-transformed saw
// exhaust [-15,-272,114] Q8, seed 1514, vCount 625, empty pool.
@Test func combatGasParticles() throws {
    for k in 571...584 {
        #expect(StarterCord.visible(attack: 5, lower: 0, upper: k) == ((572...583).contains(k)))
        #expect(!StarterCord.visible(attack: 15, lower: 0, upper: k))
        #expect(!StarterCord.visible(attack: 25, lower: 0, upper: k))
    }
    for lower in 576...578 {
        for upper in 582...584 {
            #expect(StarterCord.visible(attack: 2, lower: lower, upper: upper) == (lower >= 577 && upper == 582))
        }
    }
    // The local translation and the node origin are both shifted
    // independently, even when the whole screen point is an exact Q8.
    let line = StarterCord(right: [1,1,-1], left: [-1,0,1], player: [1,-8,-16]/4096)
    #expect(line.right * 256 == [255,257,-256])
    #expect(line.left * 256 == [-257,1,256])
    var f = BloodFixture()
    for (power, speed, poll, expected) in [(true,0,162,true), (true,0,0,false), (false,0,162,false),
                                          (true,12999,162,false), (true,0,162,true), (true,13000,162,true),
                                          (true,0,162,true), (true,0,162,false)] {
        let emits = f.effects.emitsExhaust(powered: power, speed: speed, control: poll)
        #expect(emits == expected)
    }
    f.effects.smoke(at: SIMD3<Float>(-15,272,-114)/256, weapon: .chainsaw, random: &f.random)
    #expect(f.random.seed == 2332985894 && f.effects.activeCount == 3)
    f.step()
    let particles = f.effects.sprites
    try #require(particles.count == 3)
    #expect(particles.map(\.position) == [[-286,-4398,1922],[-115,-4231,1830],[-133,-4345,1793]])
    #expect(particles.map(\.pattern) == [2806,2314,1415])
    #expect(particles.map(\.elapsed) == [170,177,185])
    #expect(particles.map(\.size) == [0,1,2])
    #expect(particles.allSatisfy { $0.smoke && $0.intensity == 48 })
    #expect(f.effects.flash == nil && f.random.seed == 2977880839)
    f.step(14)
    #expect(f.effects.activeCount == 0)
    // The partially filled final group must neither claim a nonexistent
    // 201st slot nor draw random values for it.
    var pool = BloodFixture()
    pool.random = CombatRandom(seed: 1514, recording: true)
    for _ in 1...68 { pool.effects.smoke(at: .zero, weapon: .drill, random: &pool.random) }
    #expect(pool.effects.activeCount == 200 && pool.random.draws?.count == 800)
}

// ae9ba34 EUR. The HB_BASE parent table and the two weapon banks
// produce independent Q8 transforms for hands 6 and 10. Offsets from
// env_effects.c 2155–2163. Check both tools with no flex at the origin.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatMotorAnchors() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let rows: [(Weapon, Int, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
        (.chainsaw,573,[16,-287,68],[-26,-300,54],[-15,-272,114]),
        (.chainsaw,580,[12,-254,45],[-24,-251,68],[-13,-223,87]),
        (.drill,577,[39,-281,-70],[9,-292,-23],[36,-253,-9]),
        (.drill,580,[35,-284,-42],[-59,-334,-6],[13,-258,16])
    ]
    for (weapon, key, right, left, exhaust) in rows {
        let pose = PoseSample(frame: key)
        let hands = assets.motorAnchors(weapon, lower: pose, upper: pose, action: nil,
                                       position: .zero, heading: 0, pitch: 0, yaw: 0)
        let q8 = SIMD3<Float>(256,-256,-256)
        #expect(hands.right * q8 == right && hands.left * q8 == left)
        #expect(hands.exhaust * q8 == exhaust)
    }
}

// SLES-01514, MAP2_S00. The 52 table entries below are offsets from
// 0x800cb370, independently checked against the PAL function boundaries.
// The outdoor controller omits the café-only logic in entries 46–51.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirBanks() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let resources = try CombatAssets(disc)
    let bird = resources.airScreamer
    #expect(bird.name == "BIRD" && bird.motionPath == "ANIM/BIRD.ANM")
    #expect(bird.texturePath == "CHARA/REBIRD.TIM" && bird.frameCount == 524 && bird.jointCount == 17)
    #expect(bird.motion.joints.map(\.parent) == [-1,0,16,16,3,4,16,6,7,1,9,10,1,12,1,14,0])
    let overlay = try disc.file("VIN/MAP2_S00.BIN")
    let entries = [
        0xa178,0xa3d8,0xa5cc,0xa7ec,0xa94c,0xad00,0xb070,0xb444,0xb820,0xbc10,0xbefc,0xc31c,
        0xc530,0xc754,0xc9e4,0xcda8,0xceac,0xd348,0xd424,0xd7d0,0xdb4c,0xdf14,0xe2f4,0xe6b4,
        0xea94,0xeda0,0xefc0,0xf230,0xf5dc,0xf6ec,0xfb48,0xfc5c,0xfd90,0xfe94,0x10284,0x10608,
        0x10a7c,0x10f40,0x112a8,0x11650,0x119e0,0x11bc8,0x11ef4,0x12254,0x12360,0x12794,
        0x12894,0x1289c,0x128a4,0x128ac,0x128b4,0x128bc
    ]
    #expect((0..<52).map { overlay.u32(0x253d8 + $0*4) - 0x800cb370 } == entries)
    let keys = AirScreamerMotion.allCases.flatMap { $0.track.keys }
    #expect(Set(keys) == Set(0..<524))
    try AirScreamerMotion.validate(overlay)
    for offset in [0x1a0,0x12e8+4,0x1390+32+14,0x1390+32*17+8,0x20e0,0x253d8+12*4,0x128bc] {
        var changed = overlay
        changed[offset] ^= 1
        #expect(throws: FormatError.self) { try AirScreamerMotion.validate(changed) }
    }
    #expect(throws: FormatError.self) { try AirScreamerMotion.validate(overlay.prefix(0x254a7)) }
}

@Test func combatAirClock() {
    // EUR air_screamer.c 42–97, 13113–13364 + anim.c 17–29, 213–400.
    // Original C run with an unlocked actor, flat floor, recording BonesUpdate.
    // Two traces per pair: incoming link from 440, then active at first key + 1027.
    let traces: [Int32] = [
        -490561521, -1042847632, -1240300131, -628650078, 1196827617, 1983967693,
        1145020351, -86150276, -768471850, -574899496, -1196591328, -2039144964,
        -1522282100, -156209234, 427718338, -351089412, -466807567, 407093997,
        -109955233, -1162030203, 147984721, -851446539, 1083180523, 662351093,
        2050199547, -1364756162, 364887190, -1364756162, -1581176660, 2011106241,
        387348438, 1671729250, -810792116, 2102794973, 535031247, -121866870,
        1067607076, -1283277034, 187950167, 209199142, 442680948, -769133720,
        -1398795584, 1300303083, 1428177705, -1364756162, 735079302, -806580183,
        2137599623, -101898256, 1828006420, -1199210374, -312765821, -589200985
    ]
    for motion in AirScreamerMotion.allCases {
        for active in [false, true] {
            var clock = active ? AirPlayback(motion, fraction: 1027) : AirPlayback(.standing, key: 440)
            if !active { clock.link(motion) }
            let driver = active
                ? AirPlayback.Driver(control: 3, forward: -10101, turn: 2, fall: -2785, altitude: 41222, dead: true)
                : AirPlayback.Driver(control: 1, forward: 18063, turn: 515, fall: 2123, altitude: 4672)
            var trace: Int32 = 0
            for _ in 0..<(active ? 119 : 123) {
                clock.advance(delta: active ? 164 : 163, driver: driver)
                let pose = clock.sample
                let status = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                for value in [status, clock.key, clock.time, clock.alpha, pose.frame, pose.next, Int(pose.fraction * 4096)] {
                    trace = trace &* 31 &+ Int32(value)
                }
            }
            #expect(trace == traces[2 * (motion.rawValue - 1) + (active ? 1 : 0)], "\(motion), active \(active)")
        }
    }
    var bite = AirPlayback(.standing, key: 442)
    bite.link(.standBite)
    let driver = AirPlayback.Driver(control: 12)
    bite.advance(delta: 163, driver: driver)
    #expect(bite.time == 1810432 && bite.key == 442 && bite.alpha == 1630)
    bite.advance(delta: 163, driver: driver)
    #expect(bite.time == 0 && bite.key == 442 && bite.alpha == 3260 && !bite.active)
    bite.advance(delta: 163, driver: driver)
    #expect(bite.key == 0 && bite.active)
    for _ in 0..<14 { bite.advance(delta: 163, driver: driver) }
    #expect(bite.key == 11 && bite.motion == .standing && !bite.active)
    let glide = AirPlayback(.glide)
    #expect(glide.rate(.init(control: 1, forward: 18063, fall: 2123)) == 81253)
    let walk = AirPlayback(.walk)
    #expect(walk.rate(.init(control: 1, forward: -2047)) == 81920)
    #expect(walk.rate(.init(control: 1, forward: -2048)) == -81920)
    #expect(walk.rate(.init(control: 1, forward: 2250, turn: -500)) == -90000)
    let stun = AirPlayback(.stunned)
    #expect(stun.rate(.init(control: 1, dead: true)) == 0)
    #expect(stun.rate(.init(control: 1)) == 20480)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirPoses() throws {
    // SLES-01514 BIRD.ANM at +404, 147 bytes/key. Independent signed-byte
    // interpolation, parent traversal and Q8 transforms with libkmath's sine
    // table, sharedFunc_800D7560 and 800D7B14. Coordinates in native Q12.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let model = try Library(url: URL(fileURLWithPath: path)).model("BIRD")
    func sample(_ frame: Int, _ alpha: Int) -> PoseSample {
        .init(frame: frame, next: frame + 1, fraction: Float(alpha) / 4096)
    }
    let bite = AirPose(model: model, sample: sample(2, 1588), position: .zero, yaw: 0)
    #expect(bite[.head] == [128,-5344,3104])
    let torso: [SIMD3<Int>] = [
        [0,-3504,-256],[-352,-2880,-352],[336,-2880,-352],[-384,-1760,624],[416,-1472,-816],
        [16,-4944,1392],[-336,-4896,1088],[352,-4896,1088],[0,-3504,-256]
    ]
    #expect(AirScreamerPoint.body.map { bite[$0] } == torso)
    let hover = AirPose(model: model, sample: sample(17, 2048), position: [5111,-3612,-121], yaw: 450, bend: 318)
    #expect(hover[.head] == [6288,-4704,1728])
    #expect(hover[AirScreamerPoint.body[8]] == [4560,-6848,-784])
    let glide = AirPose(model: model, sample: sample(39, 325), position: [-879,-6441,208], yaw: 3133, bend: -411)
    #expect(glide[.head] == [-3152,-10176,272])
    #expect(glide[AirScreamerPoint.body[0]] == [-80,-9552,112])
    #expect(glide[AirScreamerPoint.body[6]] == [-1360,-11040,240])
    #expect(glide[AirScreamerPoint.body[7]] == [-1312,-10864,912])
    for (frame, y) in [(315,-3232), (327,-3296), (333,-3232), (339,-3232)] {
        let pose = AirPose(model: model, sample: .init(frame: frame), position: .zero, yaw: 0)
        #expect(pose[AirScreamerPoint.body[0]] == [0,y,-832])
        #expect(pose[AirScreamerPoint.body[8]] == [0,y,-832])
    }
}

@Test func combatAirStrikeClock() {
    // EUR MAP2_S00 controls 12, 25 and 40, movement writers stubbed,
    // DamageTake returning None. AI samples before the bones at dt 163.
    // Rng_TestProbability drew 2047 and 2048 on either side of the branch.
    let rows = [
        [5,20,6,11,10,10,11,10],
        [5,26,6,24,23,23,24,23],
        [11,32,12,39,39,39,42,42]
    ]
    for (i, kind) in AirAttack.allCases.enumerated() {
        let row = rows[i]
        for connected in [false, true] {
            for alternate in [false, true] {
                for seed: UInt32 in [1541,681] {
                    var random = CombatRandom(seed: seed, recording: true)
                    var mode = alternate ? (kind == .scratch ? 5 : 3) : 1
                    var clock = AirPlayback(kind.approach)
                    var step = 0, first = -1, exit = -1, next = -1
                    for tick in 0...40 {
                        let outcome = kind.prepare(&clock, step: &step, hit: first >= 0 && connected)
                        if outcome != .stay {
                            exit = tick
                            next = kind.resume(outcome, mode: &mode, random: &random)
                            break
                        }
                        clock.advance(delta: 163, driver: .init(control: kind.control))
                        if first == -1, clock.motion == kind.motion, clock.active,
                           clock.key >= kind.motion.track.keys.lowerBound + kind.attack.window.lowerBound {
                            first = tick
                        }
                    }
                    #expect(first == row[0] && exit == row[connected ? 2 : 1])
                    if !connected {
                        #expect(next == row[alternate ? 5 : (seed == 1541 ? 3 : 4)])
                    } else {
                        #expect(next == row[alternate ? (seed == 1541 ? 6 : 7) : 3])
                    }
                    let draws = kind != .scratch && connected == alternate ? 1 : 0
                    #expect(random.draws?.count == draws)
                    #expect(mode == (alternate ? (kind == .scratch ? (connected ? 1 : 5) : 2) : 1))
                }
            }
        }
        var wrong = AirPlayback(.takeOff)
        var step = 0
        #expect(kind.prepare(&wrong, step: &step, hit: false) == .stay)
        #expect(step == 1 && wrong.motion == .takeOff)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirContacts() throws {
    // PAL body points and func_80080478 from the same independent pose
    // calculation as combatAirPoses. Combat_AttackHitLineUpdate, MeleeHitCheck
    // and HitApply with clear sight, host atan2, flat floor, seed 1514.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let model = try Library(url: URL(fileURLWithPath: path)).model("BIRD")
    let street = try combatStreet()
    let poses: [(Int, Int, Int, Int, SIMD3<Int>)] = [
        (2,1588,0,0,.zero), (17,2048,450,318,[5111,-3612,-121]), (39,325,3133,-411,[-879,-6441,208])
    ]
    let vectors: [(SIMD3<Int>, SIMD3<Int>, Int, Int)] = [
        ([16,-5040,3184],[-16,-4880,4016],-25,900),
        ([6336,-4432,1648],[6816,-4016,2176],481,679),
        ([-1408,-6592,296],[-1840,-5728,408],-859,309)
    ]
    let hits: [(Int, Int, Int, Int, SIMD3<Int>, Int)] = [
        (2,1588,0,4100,[-20,-4866,4087],90816),
        (20,0,-672,3376,[-67,-5170,3619],74304),
        (36,0,-4096,2176,[255,-4808,2325],41280)
    ]
    for (i, kind) in AirAttack.allCases.enumerated() {
        let (key, alpha, yaw, bend, base) = poses[i]
        let pose = AirPose(model: model, sample: .init(frame: key, next: key+1, fraction: Float(alpha)/4096),
                           position: base, yaw: yaw, bend: bend)
        let line = kind.line(pose)
        let (start, end, heading, pitch) = vectors[i]
        #expect(line.start == start && line.end == end)
        #expect(line.aim.yaw == heading && line.aim.pitch == pitch)
        let (frame, frac, height, z, point, damage) = hits[i]
        let target = BodyVolume.harry([0,0,-Float(z)/4096])
        let eye = SIMD3<Float>(0,1.5,0)
        let clock = AirPlayback(kind.motion, key: frame, fraction: frac)
        let real = AirPose(model: model, sample: clock.sample, position: [0,height,0], yaw: 0)
        var strike = AirStrike()
        let result = strike.update(kind, clock: clock, pose: real, eye: eye, target: target, collision: street)
        let hit = try #require(result)
        #expect(hit.sample == 1 && hit.mask == 1 && hit.impulse == .zero)
        #expect(hit.contacts.first?.point == SIMD3<Float>(point) * SIMD3<Float>(1,-1,-1) / 4096)
        var random = CombatRandom()
        #expect(random.damageQ12(kind.attack.damage) == damage)
        #expect(strike.finished && strike.hit)
        #expect(strike.update(kind, clock: clock, pose: real, eye: eye, target: target, collision: street) == nil)
        #expect(strike.finished && !strike.hit)

        if kind == .hoverBite {
            // Key 22 still overlaps Harry geometrically, one key past the window.
            let lateClock = AirPlayback(.hoverBite, key: 22)
            let latePose = AirPose(model: model, sample: lateClock.sample, position: [0,-672,0], yaw: 0)
            var late = AirStrike()
            #expect(late.update(kind, clock: lateClock, pose: latePose, eye: eye,
                                target: target, collision: street) == nil)
        }
        // Keep contact geometry constant and vary only the gate.
        let window = kind.attack.window, first = kind.motion.track.keys.lowerBound
        for offset in [window.lowerBound-1,window.lowerBound,window.upperBound-1,window.upperBound,window.upperBound+1] {
            var gate = AirStrike()
            let clock = AirPlayback(kind.motion, key: first + offset)
            let impact = gate.update(kind, clock: clock, pose: real, eye: eye, target: target, collision: street)
            #expect((impact != nil) == window.contains(offset))
        }
        var miss = AirStrike()
        for offset in window {
            let clock = AirPlayback(kind.motion, key: first + offset)
            #expect(miss.update(kind, clock: clock, pose: real, eye: eye,
                                target: .harry([4,0,0]), collision: street) == nil)
            #expect(miss.finished == (offset == window.upperBound))
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirHull() throws {
    // PAL MAP2_S00 +0x1848, 524 words. EUR sharedFunc_800D2390,
    // 800D4A80, 800D82B8 and 800D8714. C run on the joint positions
    // calculated independently in combatAirPoses, with Q12 root lookup.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let frames = try AirFrames(disc.file("VIN/MAP2_S00.BIN"))
    let model = try disc.model("BIRD")
    var flags: UInt32 = 0
    var shapes = [Int]()
    for index in 0..<524 {
        flags = flags &* 31 &+ UInt32(frames[index].flags)
        shapes.append(frames[index].shape.rawValue)
    }
    #expect(flags == 0x62b04550)
    let runs = [(1,12),(2,14),(3,30),(1,20),(4,24),(1,15),(2,15),(3,24),(2,34),(4,2),
                (3,26),(4,27),(1,60),(3,9),(2,3),(3,18),(1,7),(3,13),(2,9),(3,3),(2,18),
                (4,1),(2,24),(1,8),(2,17),(1,29),(3,21),(1,41)]
    #expect(shapes == runs.flatMap { Array(repeating: $0.0, count: $0.1) })
    let poses: [(Int, Int, Int, Int, SIMD3<Int>)] = [
        (2,1588,0,0,.zero), (17,2048,450,318,[5111,-3612,-121]),
        (39,325,3133,-411,[-879,-6441,208]), (96,0,0,0,.zero)
    ]
    let expected = [
        [-1038,-5378,-3208,695,0,2457,1966,0,328,0,-328],
        [-1244,-4684,-2964,1214,-327,2662,2293,417,505,-418,-506],
        [-1305,-4965,-3135,531,-1228,2867,2621,-979,91,978,-92],
        [-82,-862,-472,1459,0,1433,1433,0,0,0,0]
    ]
    for (index, row) in poses.enumerated() {
        let (key, alpha, yaw, bend, base) = row
        let sample = PoseSample(frame: key, next: key+1, fraction: Float(alpha)/4096)
        let pose = AirPose(model: model, sample: sample, position: base, yaw: yaw, bend: bend)
        let hull = AirHull(pose: pose, position: base, shape: frames[key].shape, frames: frames)
        var values = [hull.height,hull.top,hull.middle,hull.radius,hull.bottom,hull.outer]
        for speed in [0,1,-1] {
            let outer = hull.moving(at: base, shape: hull.shape, speed: speed, yaw: yaw, frames: frames)
            if speed == 0 { values.append(Int(outer.radius * 4096)) }
            else {
                #expect(outer.radius == 1638.0/4096)
                values += [Int(outer.point.x * 4096) - base.x,Int(-outer.point.y * 4096) - base.z]
            }
        }
        #expect(values == expected[index])
    }

    // Incoming flags demote the grounded slot. The airborne midpoint is
    // 11,312 units above the street, 5,578 above the selected gun origin.
    let street = try combatStreet()
    func body(_ key: Int, _ base: SIMD3<Int>) -> BodyVolume {
        let pose = AirPose(model: model, sample: .init(frame: key), position: base, yaw: 0)
        return AirHull(pose: pose, position: base, shape: frames[key].shape, frames: frames).volume(at: base)
    }
    let down = body(96,[0,0,8192])
    let high = body(365,[0,-8192,16384])
    let trace = CombatTrace(bodies: [down,high], collision: street, flagged: [0])
    let origin = SIMD3<Float>(0,5734.0/4096,0)
    #expect(trace.lock(from: origin, yaw: 0, previous: nil, search: AimRules().raise) == AimLock(index: 1, pitch: 1238))
    #expect(trace.first(from: origin, along: [0,0,-5]) == nil)
    #expect(trace.first(from: origin, along: high.center - origin)?.index == 1)
    #expect(trace.first(from: origin, along: down.center - origin)?.index == 0)
}

@Test func combatAirFloor() {
    // EUR sharedFunc_800D6A60. Wall result and floor injected at dt 163.
    // A floor crossing reports the reflected component only on first contact.
    let cases = [
        [-96,95,2392,0,-1,2392,0],[-96,96,2412,0,0,0,-2412],[-96,97,2440,0,0,0,-2440],
        [-12,112,3000,-16,-16,0,0],[0,-1,-128,0,-1,-128,0],[-700,83,2088,0,-617,2088,0]
    ]
    for (i, row) in cases.enumerated() {
        let offset = SIMD3(41,row[1],-56)
        let result = AirStep(from: [0,row[0],0], offset: offset, velocity: [1090,row[2],-1492],
                             contact: .init(offset: offset, height: row[3], material: 1, blocked: i == 5),
                             shape: .hovering, delta: 163, floorAt: { _ in row[3] })
        #expect(result.position == [41,row[4],-56])
        #expect(result.landed == (i == 1 || i == 2))
        #expect(result.velocity == [i == 5 ? 1030 : 1090,row[5],i == 5 ? -1408 : -1492])
        #expect(result.response == [i == 5 ? -60 : 0,row[6],i == 5 ? 84 : 0])
    }
    for floor in [-2047,-2048,-2049] {
        let result = AirStep(from: .zero, offset: [128,1,0], velocity: [3216,26,0],
                             contact: .init(offset: [128,1,0], height: floor, material: 1),
                             shape: .gliding, delta: 163, floorAt: { $0.x == 0 ? 0 : floor })
        #expect(result.blocked == (floor < -2048))
        #expect(result.position.x == (floor < -2048 ? 0 : 128))
    }
}

@Test func combatAirDamage() {
    // EUR AirScreamer_Init 780–818 and AirScreamer_DamageTake 902–1006.
    // Original C, outdoor branch, Rng_RandQ12 seed 1514, dt 163.
    let hp = [1466880,1748280,2029680]
    for (i,difficulty) in CombatDifficulty.allCases.enumerated() {
        var random = CombatRandom(recording: true)
        let life = AirHealth(difficulty: difficulty, random: &random)
        #expect(life.value == hp[i])
        #expect(random.seed == (difficulty == .normal ? 3533995073 : 2594449580))
        #expect(random.draws?.count == (difficulty == .normal ? 1 : 2))
    }
    // HP, variant, attack, pending damage, multiplier, yaw difference,
    // active row, resulting Q12 HP and response.
    let rows = [
        [390,0,1,1,4096,1365,47,1597439,0], [390,0,1,1,4096,1366,47,1597439,2],
        [390,0,1,81920,4096,0,47,1515520,0], [390,0,1,81921,4096,0,47,1515519,1],
        [390,0,0,1,4096,0,47,1597439,1], [390,0,32,409600,4915,0,47,1105940,1],
        [390,0,33,1433600,2457,0,47,737490,1], [125,0,32,20480,4096,0,47,491520,3],
        [125,0,32,20481,4096,0,47,491519,4], [126,0,32,20481,4096,0,47,495615,0],
        [2,0,32,123,4915,0,43,6415,3], [390,3,1,122880,4096,0,47,1413120,0],
        [390,3,4,122881,4096,0,47,1413119,1], [390,3,11,122881,4096,0,47,1474559,0],
        [390,3,34,720891,4096,0,47,1236995,1]
    ]
    for row in rows {
        var life = AirHealth(row[0] * 4096)
        life.contact(row[3], attack: row[2])
        let response = life.take(row[4], heading: row[5], injured: row[6] == 43, delta: 163, large: row[1] == 3)
        #expect(life.value == row[7] && response.rawValue == row[8] && life.pending == 0)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirSteering() throws {
    // EUR MAP2_S00 sharedFunc_800DF358, 800D5C90 and 800E0514 feeding
    // 800D6EC4. Actor at origin, constant target (-1040,436,2222),
    // dt 163, host atan2. No translation or floor correction in this trace.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let frames = try AirFrames(Library(url: URL(fileURLWithPath: path)).file("VIN/MAP2_S00.BIN"))
    let checkpoints = [
        [1,0,3759,-9296,228,0,0,-10,202,0,0,-245],
        [1,8,0,3480,104,0,0,-247,-455,0,0,-292],
        [1,20,0,22644,3972,0,0,-91,-455,0,0,247],
        [1,35,0,46599,3826,0,0,-5,127,0,0,-156],
        [2,0,3596,-10241,224,0,0,-10,121,0,0,-245],
        [2,8,0,-5025,47,0,0,-233,-625,0,0,-202],
        [2,20,0,0,3843,0,0,-29,-625,0,0,332],
        [2,35,0,0,3808,0,0,-10,-493,0,0,0],
        [3,0,5226,-9997,228,8,8,-10,202,217,217,-245],
        [3,8,11746,-2829,104,124,-75,-247,-466,-222,0,-292],
        [3,20,16384,0,3972,-3,-75,-91,-466,0,0,247],
        [3,35,16384,0,3826,-3,57,-5,127,0,285,-156]
    ]
    for (i, kind) in AirAttack.allCases.enumerated() {
        var movement = AirMovement(yaw: 220)
        movement.yawSpeed = 420
        movement.forward = 4411
        movement.fall = -10893
        for tick in 0..<36 {
            let angle = AimOffset.wrap(CombatAngles.angle(-1040,2222) - movement.yaw)
            let drive = AirDrive.strike(kind, angle: angle, rise: 436, frames: frames)
            movement.steer(drive, gliding: kind == .scratch, delta: 163)
            guard let expected = checkpoints.first(where: { $0[0] == i+1 && $0[1] == tick }) else { continue }
            let actual = [i+1,tick,movement.forward,movement.fall,movement.yaw,movement.pitch,movement.roll,
                          movement.bend,movement.yawSpeed,movement.pitchSpeed,movement.rollSpeed,movement.bendSpeed]
            #expect(actual == expected)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirPursuit() throws {
    // AirScreamer_Control_10/23/38. The open fixture puts Harry at
    // the origin facing the attacker. Positive Y is down in native space.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let collision = try combatStreet()
    var field = AirField(player: .zero,yaw: 2048,collision: collision,ceilings: AirCeilings([],around: .zero))
    var random = CombatRandom()
    func make(_ k: AirAttack, z: Int, y: Int? = nil) -> AirScreamer {
        let p: SIMD3<Int> = [0,y ?? (k == .standBite ? 0 : -6553),z]
        return AirScreamer(k,at: p,yaw: 0,field: field,assets: assets,random: &random)
    }
    func entry(_ k: AirAttack, z: Int, y: Int? = nil) -> Int {
        var bird = make(k,z: z,y: y)
        _ = bird.advance(field,delta: 163,random: &random)
        return bird.control
    }
    #expect(entry(.standBite,z: -3500) == 12)
    #expect(entry(.standBite,z: -3900) == 10)
    #expect(entry(.hoverBite,z: -3300) == 25)
    #expect(entry(.hoverBite,z: -3300,y: -5600) == 23)
    #expect(entry(.hoverBite,z: -3300,y: -10000) == 23)
    // 4 m/s, d = [1.4,2.2] m, allowed time strictly inside [0.35,0.55] seconds.
    #expect(entry(.scratch,z: -5650) == 38)
    #expect(entry(.scratch,z: -7300) == 40)
    // Q12_SQUARE then SquareRoot12. Adjacent Z values index entries
    // 77/78 (8984/9042), bracketing the upper limit at 2246/2260.
    #expect(entry(.scratch,z: -9043) == 40)
    #expect(entry(.scratch,z: -9044) == 38)
    field.canAttack = false
    #expect(entry(.standBite,z: -3500) == 11)
    #expect(entry(.hoverBite,z: -3300) == 24)
    #expect(entry(.scratch,z: -7300) == 38)
    field.canAttack = true
    for kind in AirAttack.allCases {
        var bird = make(kind,z: kind == .scratch ? -12288 : -8192)
        var connected = false
        for t in 0..<240 {
            let contact = bird.advance(field,delta: ((t+1)*4096)/120 - (t*4096)/120,random: &random)
            if let contact {
                #expect(contact.kind == kind)
                #expect(contact.hit.mask == 1)
                #expect(bird.control == kind.control)
                #expect(bird.strike.hit)
                #expect(bird.advance(field,delta: 34,random: &random) == nil)
                #expect(bird.control == kind.control - 1)
                connected = true
                break
            }
        }
        #expect(connected)
    }

    // A solid wall masks sight without erasing the last known point.
    let wall = StreetBarrier(start: [-3,1],end: [3,1],radius: 0,height: 3)
    let hidden = AirField(player: .zero,collision: try combatStreet(walls: [wall]),ceilings: field.ceilings)
    for kind in AirAttack.allCases {
        var bird = make(kind,z: -12288)
        _ = bird.advance(hidden,delta: 163,random: &random)
        #expect(!bird.sense.visible)
        #expect(bird.control == kind.control + 1)
        _ = bird.advance(field,delta: 163,random: &random)
        #expect(bird.sense.visible)
        #expect(bird.control == kind.control - 2)
    }
    #expect(assets.ceilings.count == 176)
    for zone in assets.ceilings {
        let point: SIMD3<Int> = [(zone.x.lowerBound + zone.x.upperBound)/2,0,(zone.z.lowerBound + zone.z.upperBound)/2]
        let hit = AirCeilings([zone],around: point).query(point)
        #expect(hit.distance == 0 && hit.height == zone.height)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirRecovery() throws {
    // Controls 16/29/44, 17/32/45 and 2. Stun and death enter
    // the same fall. Only the living body accepts a grounded finisher.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let field = AirField(player: .zero,yaw: 2048,collision: try combatStreet(),ceilings: AirCeilings([],around: .zero))
    for (k,recoil,fall) in [(AirAttack.standBite,16,17),(.hoverBite,29,32),(.scratch,44,45)] {
        var random = CombatRandom()
        let p: SIMD3<Int> = [0,k == .standBite ? 0 : -6553,k == .scratch ? -12288 : -8192]
        var bird = AirScreamer(k,at: p,yaw: 0,field: field,assets: assets,random: &random)
        let hp = bird.healthQ12
        bird.hit(50*4096,attack: 30,impulse: .zero)
        #expect(bird.healthQ12 == hp)
        _ = bird.advance(field,delta: 34,random: &random)
        #expect(bird.control == recoil && bird.healthQ12 == hp - 50*4096)
        var dead = bird
        // At the 0.6 multiplier, two numbers isolate the <=120 HP and <=0 cases.
        bird.hit((bird.hp - 80)*6827,attack: 30,impulse: .zero)
        dead.hit(1000*4096,attack: 30,impulse: .zero)
        _ = bird.advance(field,delta: 34,random: &random)
        _ = dead.advance(field,delta: 34,random: &random)
        #expect(bird.control == fall && bird.hp == 80)
        #expect(dead.control == fall && dead.hp == 0)
        for t in 0..<540 {
            let delta = ((t+1)*4096)/120 - (t*4096)/120
            _ = bird.advance(field,delta: delta,random: &random)
            _ = dead.advance(field,delta: delta,random: &random)
        }
        #expect(bird.control == 2 && bird.lowAimPriority && bird.clock.motion == .stunned)
        #expect(bird.positionQ12.y == 0)
        #expect(dead.healthQ12 == -1 && !dead.lowAimPriority)
        bird.hit(1000*4096,attack: 3,impulse: .zero)
        _ = bird.advance(field,delta: 34,random: &random)
        #expect(bird.clock.motion == .death && bird.healthQ12 == 0)
        for _ in 0..<75 { _ = bird.advance(field,delta: 163,random: &random) }
        #expect(bird.healthQ12 == -1)
    }
}

private func airPractice() throws -> World {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    return try World(map: disc.map(.opening,loadStory: false),combatAssets: CombatAssets(disc))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirSlots() throws {
    // All consumers use the NPC index even if an actor has zero HP.
    var world = try airPractice()
    let pair = try #require(world.combat)
    #expect(pair.status.enemies == 2 && pair.dogs.count == 2)
    #expect(pair.rules.opponents == .groaners)
    let pairPositions = pair.dogs.map(\.position)
    world.reset(combatRules: CombatRules(opponents: .glide))
    let snapshot = world
    let player = try #require(world.presentation.player)
    var scene = try #require(world.combat)
    let bird = try #require(scene.bird)
    let start = bird.positionQ12
    #expect(scene.enemies.count == 1 && scene.dogs.isEmpty)
    let camera = try #require(scene.cameraSubject(player,turnRate: 0,elapsed: 0).enemy)
    #expect(camera.slot == 0 && camera.height == 6553 && camera.distance == 12288)
    world.combatKey(.aim,down: true)
    world.advance(seconds: 1.0/30,controls: [],running: false)
    #expect(world.combat?.target == 0)
    #expect(world.combat?.bird?.positionQ12 != start)
    #expect(snapshot.combat?.target == nil && snapshot.combat?.bird?.positionQ12 == start)
    world.reset()
    #expect(world.combat?.status == snapshot.combat?.status)
    #expect(world.combat?.bird?.positionQ12 == start)
    world.reset(combatRules: CombatRules())
    #expect(world.combat?.dogs.map(\.position) == pairPositions)
    #expect(world.combat?.bird == nil)
    #expect(snapshot.combat?.bird?.control == 38)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirStreet() throws {
    // Exercise weapon_data.c 40–42 through World on the same street at
    // both render rates. Compare common presentation instants, including RNG.
    var world = try airPractice()
    for (preset,kind) in [(CombatOpponents.ground,AirAttack.standBite),(.hover,.hoverBite),(.glide,.scratch)] {
        var baseline: [[Int]]?
        for rate in [120,30] {
            world.reset(combatRules: CombatRules(opponents: preset))
            let start = try #require(world.combat?.bird?.positionQ12)
            var trace: [[Int]] = []
            var hit = false, engaged = false
            for i in 1...rate*2 {
                world.advance(seconds: 1.0/Double(rate),controls: [],running: false)
                guard let scene = world.combat, let bird = scene.bird else { Issue.record("Lost practice slot"); return }
                let status = scene.status
                hit = hit || status.hurt
                engaged = engaged || bird.attack == kind
                if i.isMultiple(of: rate/30) {
                    let p = bird.positionQ12
                    trace.append([p.x,p.y,p.z,bird.yaw,bird.clock.key,bird.clock.time,bird.control,bird.step,
                                  scene.injury.health,scene.injury.pending,Int(scene.random.seed)])
                }
            }
            if let baseline { #expect(trace == baseline) }
            else { baseline = trace }
            let scene = try #require(world.combat)
            #expect(engaged && hit && scene.bird?.positionQ12 != start)
            #expect(scene.status.rules.opponents == preset && scene.status.enemies == 1)
            #expect(scene.hp < 100 && !world.inCutscene)
            world.reset()
            #expect(world.combat?.bird?.positionQ12 == start)
            #expect(world.combat?.status.hp == 100)
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirInjury() throws {
    // Combat_HitApply followed on the next player update by Player_ReceiveDamage.
    // The opening doubles the randomized amount on all three difficulties.
    var world = try airPractice()
    for (preset,id,base,sound) in [(CombatOpponents.ground,40,22,1329),(.hover,41,18,1329),(.glide,42,10,1327)] {
        world.reset(combatRules: CombatRules(opponents: preset))
        world.combatKey(.aim,down: true)
        var pending = 0, delivered = 0
        for _ in 0..<220 {
            world.advance(seconds: 1.0/120,controls: [],running: false)
            guard let s = world.combat, let b = s.bird else { Issue.record("Missing Air Screamer"); return }
            if pending > 0 {
                #expect(s.injury.pending == 0 && s.injury.attacker == nil)
                #expect(s.injury.health == 409600 - pending * 2)
                let expected = id == 40 ? 718...732 : 801...815
                #expect(s.injury.animation?.clip.keys == expected)
                #expect(s.injury.headReaction == (id != 40))
                #expect(s.sounds.map { $0.sample.id }.contains(sound))
                #expect(s.target == nil && s.reacting && s.phase == .lowered)
                delivered += 1
                pending = 0
            } else if s.injury.pending > 0 {
                #expect(b.attack?.rawValue == id && b.strike.hit)
                #expect(s.injury.attacker == 0 && s.hp == 100)
                #expect(s.injury.pending % base == 0 && (3584...4608).contains(s.injury.pending/base))
                #expect(s.target == 0 && !s.reacting)
                pending = s.injury.pending
            }
        }
        #expect(delivered == 1 && pending == 0)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirWeapons() throws {
    // Ranged attacks use the current 3D hull. A pipe strike while
    // facing the hovered target selects the separate rear reaction.
    var world = try airPractice()
    for (preset,weapon,reaction) in [(CombatOpponents.ground,Weapon.handgun,16),(.hover,.pipe,30),
                                    (.hover,.rifle,32),(.glide,.rifle,45)] {
        world.reset(combatRules: CombatRules(opponents: preset))
        let initial = try #require(world.combat?.bird?.healthQ12)
        world.combatKey(.select(weapon),down: true)
        world.combatKey(.aim,down: true)
        var connected = false, knockdown = false, injured = false, retired = false
        for t in 0..<540 {
            if t >= 60 && (t-60) % 40 == 0 { world.combatKey(.attack,down: true) }
            if t >= 60 && (t-60) % 40 == 13 { world.combatKey(.attack,down: false) }
            world.advance(seconds: 1.0/120,controls: [],running: false)
            guard let scene = world.combat, let bird = scene.bird else { Issue.record("Missing slot"); return }
            if bird.control == reaction && scene.status.hit && bird.healthQ12 < initial { connected = true }
            if bird.control == 31 { injured = true }
            if bird.control == 2 && bird.positionQ12.y >= -128 { knockdown = true }
            if bird.healthQ12 < 0 && scene.target == nil && scene.status.enemies == 0 { retired = true }
        }
        #expect(connected)
        if weapon == .pipe { #expect(injured) }
        else { #expect(knockdown && retired) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirDeath() throws {
    // No input. One attack may not queue damage twice during a single
    // animation, even if Harry stays in the volume until the last key.
    var world = try airPractice()
    world.reset(combatRules: CombatRules(opponents: .ground))
    var contacts = 0, pending = 0, expected = 409600
    for _ in 0..<(120*40) {
        world.advance(seconds: 1.0/120,controls: [],running: false)
        guard let s = world.combat, let bird = s.bird else { Issue.record("Lost actor"); return }
        if pending > 0 {
            expected -= pending * 2
            #expect(s.injury.health == (expected < 0 ? -1 : expected))
            #expect(s.injury.pending == 0)
            pending = 0
        }
        if s.injury.dead {
            #expect(s.status.hp == 0 && s.fall != nil)
            #expect(s.injury.animation?.clip.keys == 678...713)
            break
        }
        if s.injury.protection != nil {
            #expect(bird.attack == nil)
            #expect(s.injury.pending == 0)
        }
        if s.injury.pending > 0 {
            #expect(bird.strike.hit)
            pending = s.injury.pending
            contacts += 1
        }
    }
    #expect(contacts >= 3 && world.combat?.injury.dead == true)
    world.reset()
    #expect(world.combat?.hp == 100 && world.combat?.injury.protection == nil)
    #expect(world.combat?.bird?.control == 10)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirVoice() throws {
    // EUR sharedFunc_800D2274 and 800D2390 compiled together with the
    // PAL 524 flags, a flat floor and the event schedule below. Hash order
    // is cue ID then volume, or just the ID for Sd_SfxStop.
    var world = try airPractice()
    let frames = try #require(world.combatAssets?.airFrames)
    let bank = frames.sounds
    #expect(bank.map { $0.cue.rawValue } == [1313,1316,1376,1377,1378,1379,1380,1381,1382,1383,1316])
    #expect(bank.map(\.volume) == [128,128,128,196,128,128,196,128,128,128,196])
    let runs: [(Int,Int,Int,UInt32,UInt32)] = [
        (1,0,37,0x13845c09,0x48109800), (2,819,44,0xb2851b88,0x413be200),
        (7,0,33,0xe0b85849,0x96662000), (0,0,33,0xe0b85849,0x96662000),
        (12,1200,33,0xe0b85849,0x96662000), (1,510,48,0x7aa1aec8,0xf2e65a00)
    ]
    for (material,altitude,count,output,latches) in runs {
        var voice = AirVoice()
        var sounds: UInt32 = 0, pending: UInt32 = 0
        var played = 0, stops = 0
        for key in 0..<524 {
            if [21,310,405].contains(key) { voice.attack() }
            if key == 4 || key == 14 { voice.strike(.standBite) }
            if key == 39 { voice.strike(.scratch) }
            if key == 66 || key == 100 || key == 499 { voice.hurt(dead: false) }
            if key == 495 { voice.hurt(dead: true) }
            if key == 496 { voice.cry() }
            voice.emit(bank,health: key < 495 ? 1 : 0) { sample, volume in
                sounds = sounds &* 31 &+ UInt32(sample.id)
                if case .stop(let cue) = sample {
                    #expect(key == 495 && cue == .airCry)
                    stops += 1
                } else {
                    sounds = sounds &* 31 &+ UInt32(volume)
                    played += 1
                }
            }
            voice.sample(frames[key],altitude: altitude,material: material)
            pending = pending &* 31 &+ UInt32(voice.pending)
        }
        #expect(stops == 1 && played == count)
        #expect(sounds == output && pending == latches)
    }
    // Six metres to the right, camera at Harry, full attenuation factor.
    // 1383 has -30 trim and no explicit pitch. Vc_StereoBalanceGet saturates at 127.
    let camera = CameraPose(position: .zero,yaw: 0,pitch: 0)
    let event = CombatSound(.cue(.airTransition),at: [6,0,0],volume: 128,player: .zero,camera: camera)
    #expect(event.mix.volume == 128 && event.mix.balance == 127 && event.mix.fine == 0)
    #expect(event.mix.left == 1 && event.mix.right == 49)

    for preset in [CombatOpponents.ground,.hover,.glide] {
        world.reset(combatRules: CombatRules(opponents: preset))
        var previous: SIMD3<Float>?
        var order: [Int] = []
        for _ in 0..<200 {
            let at = world.combat?.bird?.position
            world.advance(seconds: 1.0/120,controls: [],running: false)
            guard let s = world.combat else { break }
            let events = s.sounds
            for event in events where event.sample == .cue(.airAttack) {
                #expect(event.position == at && event.gain == 128)
                order.append(event.sample.id)
            }
            if previous != nil {
                let hurt = preset == .glide ? 1327 : 1329
                let effect = preset == .glide ? 1316 : 1313
                let pair = events.filter { $0.sample.id == hurt || $0.sample.id == effect }
                #expect(pair.map { $0.sample.id } == [hurt,effect])
                #expect(pair.last?.position == previous)
                order += pair.map { $0.sample.id }
                break
            }
            if s.injury.pending > 0 { previous = s.bird?.position }
        }
        #expect(order == (preset == .glide ? [1379,1327,1316] : [1379,1329,1313]))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirNavigation() throws {
    // EUR ae9ba34 air_screamer.c. C controls and their original target
    // and probability helpers, type 0, slot 0, 427 HP, threat 0.5,
    // flat open ground. Stubbed LOS clear, height and launch permitted,
    // no damage, drops, steering feedback or sound. For each of 12,768
    // inputs fold the resulting control, step, timer, draw count, raw
    // animation status and target XYZ in that order. Keep the hashes
    // separate by control to isolate discrepancies in the state graph.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    var field = AirField(player: [0,0,20480],yaw: 2048,collision: try combatStreet(),ceilings: AirCeilings([],around: .zero))
    let references: [(control: Int, last: Int, expected: UInt32)] = [
        ( 4, 6,0xe7edd7b0),
        (18, 6,0x294d1ce8),
        (33, 5,0xfa7dca0b),
        ( 6, 7,0xc4776e4e),
        ( 7, 7,0x07a9ca48),
        (20, 7,0x3358127c),
        (21, 7,0x9fa62140),
        (35,11,0x2c6faf7c),
        (36,11,0x19c74d94),
        ( 8, 5,0x458f3a3c),
        (22, 5,0x335d9360),
        (37, 6,0x411b6250),
        (13, 4,0x551cf9ce),
        (26, 4,0x4802a710),
        (41, 6,0xccb37420),
        (14, 5,0x6bafc630),
        (27, 5,0x3e9602f0),
        (42, 5,0x65967ad0),
        (15, 0,0x74e160e0),
        (28, 0,0x093d3b98),
        (43, 0,0x28a40378)
    ]
    for (control,last,expected) in references {
        let kind: AirAttack = control < 18 ? .standBite : (control < 33 ? .hoverBite : .scratch)
        var rng = CombatRandom()
        let p: SIMD3<Int> = [0,kind == .standBite ? 0 : -6553,0]
        var base = AirScreamer(kind,at: p,yaw: 0,field: field,assets: assets,random: &rng)
        base.control = control
        base.sense.threat = 2048
        base.sense.distance = 20480
        var check: UInt32 = 0
        for (timer,distance,mode) in [(0,20480,2),(5120,1024,2),(8000,24576,5)] {
            base.timer = timer
            base.target.z = distance
            base.mode = mode
            base.alert = mode == 5
            for step in 0...last {
                for flags in 0..<8 {
                    base.sense.audible = flags & 1 != 0
                    base.sense.nearby = flags & 2 != 0
                    base.sense.visible = flags & 4 != 0
                    field.noise = base.sense.audible ? 4 : 0
                    for seed: UInt32 in [1514,2,0,4579] {
                        var actor = base
                        actor.step = step
                        var random = CombatRandom(seed: seed,recording: true)
                        _ = actor.decide(field,delta: 163,random: &random)
                        let status = Int(actor.clock.motion.rawValue) * 2 + (actor.clock.active ? 1 : 0)
                        let t = actor.target
                        for v in [actor.control,actor.step,actor.timer,random.draws?.count ?? -1,status,t.x,t.y,t.z] {
                            check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
                        }
                    }
                }
            }
        }
        #expect(check == expected, "Air Screamer control \(control)")
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirDetour() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let wall = StreetBarrier(start: [-0.8,-2.5],end: [0.8,-2.5],radius: 0,height: 3)
    let field = AirField(player: [0,0,20480],yaw: 2048,collision: try combatStreet(walls: [wall]),
                         ceilings: AirCeilings([],around: .zero))
    for kind in AirAttack.allCases {
        let start: SIMD3<Int> = [0,kind == .standBite ? 0 : -6553,0]
        var setup = CombatRandom()
        let base = AirScreamer(kind,at: start,yaw: 0,field: field,assets: assets,random: &setup)
        for rate in [25,120] {
            var bird = base
            var random = CombatRandom(seed: 1514)
            var crossed = false, reacquired = false, hit = false
            for tick in 0..<(rate * 15) {
                let previous = bird.positionQ12
                let delta = (tick+1)*4096/rate - tick*4096/rate
                let contact = bird.advance(field,delta: delta,random: &random)
                if tick == 0 {
                    #expect(!bird.sense.visible)
                    #expect(bird.control == kind.control + 1)
                    // 800D4E84. Tied lanes at ±22.5°, choose the first
                    // in the nine-ray scan. The obstacle blocks the centre.
                    #expect(bird.waypoint.x == -1567 * 8)
                    #expect(bird.waypoint.z == 3784 * 8)
                }
                if previous.z < 10240 && bird.positionQ12.z >= 10240 {
                    #expect(abs(bird.positionQ12.x) > 3277)
                    crossed = true
                }
                if bird.sense.visible && [10,23,38].contains(bird.control) { reacquired = true }
                if contact != nil {
                    #expect(crossed && reacquired)
                    hit = true
                    break
                }
            }
            #expect(hit)
        }
    }
}


@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatAirSignals() throws {
    // EUR 800D3758 records the old bearing/distance before proximity
    // and sound move the remembered head. A successful ray wins over both.
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let assets = try CombatAssets(Library(url: URL(fileURLWithPath: path)))
    let wall = StreetBarrier(start: [-3,-2.5],end: [3,-2.5],radius: 0,height: 3)
    let ceilings = AirCeilings([],around: .zero)
    let hidden = AirField(player: [0,0,20480],collision: try combatStreet(walls: [wall]),ceilings: ceilings)
    var visible = AirField(player: hidden.player,collision: try combatStreet(),ceilings: ceilings)
    visible.noise = 30
    var random = CombatRandom()
    for kind in AirAttack.allCases {
        let start: SIMD3<Int> = [0,kind == .standBite ? 0 : -6553,0]
        var base = AirScreamer(kind,at: start,yaw: 0,field: hidden,assets: assets,random: &random)
        base.sense.head = [24576,-6553,0]
        base.hasDetectedPlayer = false
        base.change(kind.watch)
        base.step = 2
        // At five metres and Normal difficulty, hearing requires a
        // signal of 4/3.5 (walking) or 3.5/2.5 (airborne) in Q4.
        let threshold = kind == .standBite ? 19 : 23
        for strength in [threshold-1,threshold,threshold+1] {
            var field = hidden
            field.noise = strength
            var bird = base
            _ = bird.advance(field,delta: 163,random: &random)
            #expect(!bird.sense.visible && !bird.sense.nearby)
            #expect(bird.sense.distance == 24576 && bird.sense.bearing == 1024)
            #expect(bird.sense.audible == (strength >= threshold))
            let head: SIMD3<Int> = strength < threshold ? base.sense.head : [0,-4505,strength << 8]
            #expect(bird.sense.head == head)
            #expect(bird.control == kind.watch)
            #expect(bird.step == (strength >= threshold ? 3 : 2))
            #expect(!bird.hasDetectedPlayer)
        }
        // Seeing the player transitions through investigation. The
        // awareness bit is only set on entry to evaluation.
        for next in [kind.investigate,kind.evaluate] {
            _ = base.advance(visible,delta: 163,random: &random)
            #expect(base.sense.visible && base.sense.audible)
            #expect(base.sense.head == [0,-6553,20480])
            #expect(base.control == next)
            #expect(!base.hasDetectedPlayer)
        }
        _ = base.advance(visible,delta: 163,random: &random)
        #expect(base.hasDetectedPlayer)
        base.change(kind.disengage)
        _ = base.decide(hidden,delta: 163,random: &random)
        #expect(!base.hasDetectedPlayer)
        #expect(base.control == kind.patrol && base.step == 0)
    }
}

@Test func combatHeadReaction() throws {
    // Player_ReceiveDamage 7211–7214 records the attack even when a
    // gait transition defers it. Death takes precedence over that row.
    var injury = PlayerInjury()
    injury.contact(4096, from: 0, attack: 42)
    let delayed = injury.receive(heading: 2048, changingGait: true)
    #expect(!delayed)
    #expect(injury.pending == 4096 && injury.animation == nil)
    let accepted = injury.receive(heading: 2048, changingGait: false)
    #expect(accepted)
    #expect(injury.animation?.clip.keys == 801...815 && injury.headReaction)
    _ = injury.advance(delta: 163)
    let key = injury.animation?.key
    injury.contact(4096, from: 0, attack: 40)
    let repeatHit = injury.receive(heading: 0, changingGait: false)
    #expect(!repeatHit)
    #expect(injury.animation?.key == key && injury.headReaction && injury.hp == 96)
    injury.contact(50 * 4096, from: 0, attack: 41)
    _ = injury.receive(heading: 0, changingGait: false)
    #expect(injury.dead && !injury.headReaction && injury.animation?.clip.keys == 678...713)

    let street = try combatStreet(), step = CombatStep(vCount: 630)
    var player = TownPlayer(collision: street)
    player.place(at: .zero, facing: 0, collision: street)
    player.stage(.idle, seconds: 0, speed: 3, collision: street)
    player.startInjury(carrySpeed: true, collision: street)
    player.moveDuringInjury(step, carrySpeed: true, actors: [], collision: street)
    // 3.0 Q12 minus (1638 * 163 / 136) / 2, then integrate.
    #expect(player.speed * 4096 == 11307 && player.position.z * 4096 == -449)
    for _ in 0..<12 {
        player.moveDuringInjury(step, carrySpeed: true, actors: [], collision: street)
    }
    #expect(player.speed == 0)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatHeadBank() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let assets = try CombatAssets(disc)
    let opening = try disc.file("ANIM/HB_M0S00.ANM"), town = try disc.file("ANIM/HB_M2S00.ANM")
    let range = (125 * 156)..<(140 * 156)
    #expect(assets.mapBank[range] == town[range])
    #expect(assets.mapBank.prefix(range.lowerBound) == opening.prefix(range.lowerBound))
    #expect(assets.mapBank.dropFirst(range.upperBound) == opening.dropFirst(range.upperBound))
    // Independent Q8 composition of HB_BASE bones 1,3–6 and 1,7–10
    // with the signed bytes of HB_M2S00, y bias 255, chainsaw socket.
    let samples: [(Int, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = [
        (801, [-16,-372,69], [-121,-340,49], [-68,-397,80]),
        (808, [60,-321,119], [-79,-261,-18], [58,-318,177]),
        (815, [59,-254,-2], [-58,-250,13], [76,-200,-12])
    ]
    for (key, right, left, exhaust) in samples {
        let pose = PoseSample(frame: key)
        let hands = assets.motorAnchors(.chainsaw, lower: PoseSample(frame: 0), upper: nil,
                                        action: pose, position: .zero, heading: 0, pitch: 0, yaw: 0)
        let q8 = SIMD3<Float>(256,-256,-256)
        #expect(hands.right * q8 == right && hands.left * q8 == left)
        #expect(hands.exhaust * q8 == exhaust)
        let mesh = assets[.chainsaw].vertices(hero: assets.hero, locomotion: pose, from: nil,
                                             blend: 1, upper: nil, weight: 0, pitch: 0, mapBank: assets.mapBank)
        #expect(!mesh.item.isEmpty && mesh.item.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }
}

// ae9ba34 EUR env_effects.c 42–95,346–380,678–780,1803–1859,
// 1884–1995,2065–2080 compiled in isolation. Seed 1514, NPC #2,
// (-153,0,855), floor 0, dry, Q12 dt=164. Each run starts empty.
@Test func combatBloodPools() throws {
    let rows = [
        [[0,-123,1353,131,2,0],[1,-671,768,116,3,0]],
        [[0,661,837,131,2,0],[1,-1010,641,116,3,0]],
        [[0,6,744,131,2,0],[1,426,650,116,3,0]],
        [[0,-470,669,58,2,6],[1,746,1194,60,3,6],[2,400,1283,66,3,6]],
        [[0,-37,-266,90,2,0],[1,487,-968,94,3,0],[2,158,-2950,82,3,0]],
        [[0,424,1230,60,2,6]], [[0,-617,483,60,2,6]],
        [[0,-267,359,106,2,0],[1,664,1114,95,3,0]]
    ]
    let step = CombatStep(vCount: 632)
    try #require(step.delta == 164)
    for (index,layout) in BloodLayout.allCases.enumerated() {
        var fx = CombatEffects()
        var stream = CombatRandom()
        let yaw = [0,-1024,512,705,2037,512,512,512][index]
        fx.spill(layout, owner: 2, at: [-153,0,855], yaw: yaw, surface: pavement, random: &stream)
        let seeds: [UInt32] = [1778080517,2400099796,2977880839]
        #expect(stream.seed == seeds[rows[index].count-1])
        #expect(fx.activeCount == rows[index].count && fx.splats.allSatisfy { $0 == -1 })
        for tick in 1...212 {
            var probes: [SIMD2<Int>] = []
            fx.advance(step, camera: particleCamera, ownerCount: 3, surface: { p in
                probes.append(p)
                return pavement(p)
            }, random: &stream) { _ in .zero }
            guard layout == .scratcher else { continue }
            if tick == 50 {
                #expect(fx.pools.map(\.slot) == [0,2])
                #expect(fx.pools.map(\.sample) == [3116,4100])
                #expect(fx.pools.map(\.radius) == [8,13])
                #expect(stream.seed == 3102456317)
            }
            if tick == 75 {
                #expect(fx.pools.map(\.sample) == [7216,3772,8200])
                #expect(fx.pools.map(\.radius) == [20,11,26])
                #expect(probes.count == 12)
                #expect(probes.enumerated().filter { $0.offset % 4 == 0 }.map(\.element)
                        == [[-630,509],[666,1194],[192,1075]])
                #expect(stream.seed == 2624125951)
                let odd = try #require(fx.pools.first { $0.slot == 1 })
                #expect(odd.vertex(0,0) * 256 == [35,0,-63])
                #expect(odd.vertex(4,4) * 256 == [55,0,-83])
                #expect(odd.tile(0,0).texel(0) == [224,96])
                #expect(odd.tile(3,3).texel(3) == [255,127])
            }
        }
        let state = fx.pools.map { [$0.slot,$0.position.x,$0.position.z,$0.radius,$0.pattern,$0.tile(0,0).palette] }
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
    f.effects.spill(.scratcher, owner: 0, at: [-153,0,855], yaw: 705, surface: { _ in
        defer { probes += 1 }
        return BloodSurface(height: probes == 1 ? 615 : -614, material: 7)
    }, random: &f.random)
    #expect(f.random.seed == 2332985894 && f.effects.activeCount == 2)
    f.step(220)
    #expect(f.effects.pools.map(\.slot) == [0,2])
    let third = try #require(f.effects.pools.last)
    #expect(third.position == [2027,0,2263] && third.limit == 71 && third.pattern == 1)

    // Strict delay, inclusive 20 m Manhattan range. A growth probe
    // sees all four corners even when the first one stops the spread.
    for (height,material) in [(0,0),(0,7),(0,12),(615,1),(-615,1),(614,1)] {
        var p = CombatEffects.Pool(slot: 0, owner: 0, layout: .air, position: .zero,
                                   pattern: 1, limit: 82, time: 8191)
        var r = CombatRandom(recording: true)
        probes = 0
        func tick(_ dt: Int, _ far: Int = 0, rain: Bool = false) -> Bool {
            p.advance(delta: dt, eye: [40960,40960+far], rain: rain, surface: { _ in
                probes += 1
                return BloodSurface(height: height, material: material)
            }, random: &r)
        }
        #expect(!tick(2049) && p.waiting)
        #expect(!tick(1) && !p.waiting && p.time == 0)
        #expect(!tick(10240,1) && probes == 0 && r.draws?.isEmpty == true)
        #expect(tick(164) && probes == 4 && p.radius == 41 && r.draws?.count == 1)
        let open = height == 614
        #expect(p.limit == (open ? 82 : 41) && p.time == (open ? 10404 : 20480))
        #expect(tick(164) && probes == (open ? 8 : 4))
        #expect(!tick(45*4096,1,rain: true))
        #expect(tick(164,rain: true) && p.time == 45*4096 && p.intensity == 32)
    }

    var full = CombatEffects()
    var r = CombatRandom(recording: true)
    for _ in 0..<68 { full.spill(.air, owner: 0, at: .zero, yaw: 0, surface: pavement, random: &r) }
    #expect(full.activeCount == 200 && r.draws?.count == 1000)
    #expect(full.splats.allSatisfy { $0 < 0 })
}

// Groaner_ControlDeath, groaner.c 998–1040. Only an incoming
// death-end row with zero motion may set flag 6, even if targeted.
@Test func combatGroanerBlood() {
    let arena = RangeFixture(distance: 4).collision
    for (heading, layout) in [(Float.pi,BloodLayout.groanerFront),(-Float.pi/2,.groanerRight),
                              (Float.pi/2,.groanerLeft)] {
        var dog = Groaner(.zero, collision: arena, stats: GroanerStats(healthQ12: 4096, speedQ12: 4096))
        var stream = CombatRandom(), clock = NativeSteps(), found: [BloodLayout] = []
        dog.hit(damageQ12: 4096, heading: heading)
        for t in 0..<1200 {
            let atRest = dog.phase == .down && !dog.movement.airborne && dog.movement.speed == 0
            let position = ParticlePoint(particle: dog.position)
            let yaw = dog.movement.yaw
            dog.advance(clock.next(), towards: [0,0,-2], awake: true, canAttack: true,
                        collision: arena, random: &stream, targeted: t < 1150) { type, p, a, _ in
                #expect(atRest && p == position && yaw == a)
                found.append(type)
            }
        }
        #expect(found == [layout])
        #expect(dog.healthQ12 == -1)
    }
}
