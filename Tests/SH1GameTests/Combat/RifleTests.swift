import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR combat.c 449–606, 1291–1317, 1406–1421, row 33.
// Isolated pellet, aimed straight along PS1 +Z at half a metre height.
// Rng_SetSeed just before spread. The C hit callback supplies a valid
// enemy and omits blood. Swift must also intersect its cylinder.
@Test func combatRifleShot() throws {
    let rifle = GunAttack.rifle
    #expect(rifle.row == 33 && rifle.capacity == 6 && rifle.pellets == 1)
    for (time, radius) in [(0, 59), (2048, 59), (2268, 57), (4050, 42), (5120, 34), (8192, 8), (9000, 8)] {
        #expect(rifle.spreadRadius(aimTime: time, target: nil) == radius)
    }
    for (z, expected) in [(8255, 0), (8256, 30), (8257, 30), (20582, 30), (20583, 59), (20584, 59)] {
        #expect(rifle.spreadRadius(aimTime: 0, target: ShotTarget(deltaQ12: [0, 0, z])) == expected)
    }
    for (dark, fallen, radius) in [(false, false, 30), (true, false, 114), (false, true, 29), (true, true, 111)] {
        let target = ShotTarget(deltaQ12: [11675, 11577, 1017], fallen: fallen)
        #expect(rifle.spreadRadius(aimTime: 0, target: target, dark: dark) == radius)
    }
    let arena = RangeFixture(distance: 6).collision
    let ray = GunRay(origin: [0, 0.5, 0], yaw: 0, pitch: 1024)
    func fire(_ z: Float, seed: UInt32, time: Int = 0, target: Bool = true) -> ([ShotContact], CombatRandom) {
        let body = BodyVolume(center: [0, 0.5, -z], bottom: 0, top: 1, radius: 0.4)
        let trace = CombatTrace(bodies: [body], collision: arena)
        let victim = ShotTarget(deltaQ12: [0, 0, Int(z * 4096)])
        var stream = CombatRandom(seed: seed, recording: true)
        let hits = stream.fire(weapon: .rifle, ray: ray, aimTime: time, target: target ? victim : nil, trace: trace)
        return (hits, stream)
    }
    for (seed, z, damage, push, final) in [
        (UInt32(1514), Float(8), 1301650, SIMD3<Int>(31, -44, 2047), UInt32(3052196542)),
        (1514, 2, 1301650, [0, 0, 2048], 3052196542), (42, 8, 1510600, [28, -7, 2048], 955863294),
    ] {
        let (hits, stream) = fire(z, seed: seed)
        #expect(hits.count == 1)
        let hit = try #require(hits.first)
        #expect(hit.damage == damage && hit.index == 0)
        #expect(ParticlePoint(particle: hit.impulse) == push)
        #expect(stream.seed == final)
        #expect(stream.draws?.map(\.caller) == [.spread, .radius, .angle, .damage])
    }
    let (near, _) = fire(14.75, seed: 42, time: 8192, target: false)
    #expect(near.count == 1)
    let (far, miss) = fire(15.5, seed: 1514, target: false)
    #expect(far.isEmpty && miss.seed == 2009435163)
    #expect(miss.draws?.map(\.caller) == [.spread, .radius, .angle])
}

// ae9ba34 EUR func_80063A50 type 17 and func_80064334 type 22,
// seed 1514. Same visibility and wind assumptions as combatParticlePackets.
// Smoke drifts after 163, expires after 1433 and draws its last packet.
@Test func combatRifleParticles() throws {
    var f = BloodFixture()
    f.effects.shoot(at: .zero, yaw: 0, pitch: 1024, weapon: .rifle, random: &f.random)
    let packets = [
        [98, 0, 48], [98, 185, 105], [114, 346, 92], [130, 515, 77], [144, 664, 65],
        [158, 812, 53], [176, 999, 37], [192, 1162, 23], [207, 1314, 10],
    ]
    for t in 1...11 {
        f.step()
        if t <= 2 {
            let flash = try #require(f.effects.flash)
            #expect(flash.weapon == .rifle && flash.roll == 338 && !flash.mirrored)
            let strips: [[SIMD3<Int>]] = [
                [[2, -15, 44], [10, -10, 44], [-5, -3, 0], [4, 2, -1]],
                [[10, 9, 44], [2, 14, 44], [4, -3, -1], [-5, 2, 0]],
                [[-12, -10, 44], [-3, -15, 44], [-5, 2, -1], [4, -3, 0]],
            ]
            for (i, expected) in zip([0, 2, 5], strips) {
                let v = flash.strip(i).map { ParticlePoint(particle: $0) &>> 4 }
                #expect(v == expected)
            }
        } else {
            #expect(f.effects.flash == nil)
        }
        if t <= packets.count {
            #expect(f.effects.sprites.map(\.row) == [5, 6, 7])
            let smoke = try #require(f.effects.sprites.first)
            #expect([smoke.position.x, smoke.sample, smoke.intensity] == packets[t - 1])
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
        f.scene.tick(
            CombatStep(vCount: 625), player: &f.player, controls: controls,
            running: false, collision: f.collision)
    }
    for spare in [0, 6] {
        var f = RangeFixture(distance: 25)
        f.tap(.select(.rifle))
        f.scene.key(.aim, down: true)
        for t in 1...62 {
            if t == 16 {
                f.scene.ammunition = CombatAmmunition(
                    unlimited: false,
                    inventory: [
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
                if t == 18 { #expect(f.scene.upper.frame == 604 && f.scene.upper.fraction == 2592.0 / 4096) }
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
    for (tickOfPress, status) in [(1, 73), (16, 61)] {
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
    let limits = [0, 0, 0, 0, 0, 0, 28, 60, 99, 140, 190, 240, 294, 360, 423, 500]
    for (n, expected) in limits.enumerated() {
        let v = PlayerFlex.rotation(.rifle, x: 811, y: 785, poll: n, from: 0, immediate: false, delta: 162)
        #expect(v.0 == expected && v.1 == min(384, expected))
    }
    for button in [Control.forward, .backward, .stepLeft, .stepRight, .right] {
        var f = RangeFixture(distance: 25)
        let start = f.player.position
        let yaw = f.player.yaw
        f.tap(.select(.rifle))
        f.scene.key(.aim, down: true)
        for t in 1...26 {
            if t == 17 { f.scene.key(.aim, down: false) }
            f.scene.tick(
                CombatStep(vCount: 625), player: &f.player, controls: t < 3 ? [] : [button],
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
    for hz in [120, 30] {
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
    for (weapon, expected) in [
        (Weapon.handgun, [96, 148, 200]), (.shotgun, [100, 158, 217]), (.rifle, [51, 123, 195]),
    ] {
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
