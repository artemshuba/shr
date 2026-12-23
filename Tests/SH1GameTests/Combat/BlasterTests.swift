import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// ae9ba34 EUR player_control.c 2823–3090, 3626–3651, 3820–4164,
// 4907–4935, 5053–5141, 5464–5553, 7465–7468, 7958–7991
// and weapon_anim_data.c 132–149. vCount 625. Empty or retained
// aligned search, tap or hold starting on update 13. Static target
// for the timing oracle. The arena also supplies a moving Groaner.
@Test func combatBlasterActions() {
    for locked in [false, true] {
        for hold in [false, true] {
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
                f.scene.tick(
                    CombatStep(vCount: 625), player: &f.player, controls: [], running: false, collision: f.collision)
                let key = f.scene.upper.frame
                let status = f.scene.status
                #expect(status.weapon == .blaster && status.rounds == nil && status.reserve == nil)
                #expect(!status.reloading && f.scene.ammunition[.blaster] == .init(loaded: 1, reserve: 0))
                #expect(f.scene.effects.flash == nil && !f.scene.effects.sprites.contains { $0.smoke })
                #expect(
                    (f.scene.effects.beam != nil) == (9..<release).contains(t),
                    "locked \(locked) hold \(hold) poll \(t)")
                if t == 8 { #expect(key == 573) }
                if t == 9 { #expect(key == 574 && f.scene.phase == .raising) }
                if t == 10 { #expect(f.scene.phase == .aiming && f.scene.track?.status == (locked ? 65 : 57)) }
                if t == 14 { #expect(f.scene.track?.status == (locked ? 61 : 73) && key == (locked ? 575 : 574)) }
                if !hold && t == 23 { #expect(f.scene.track?.status == (locked ? 61 : 69)) }
                if t == release + 1 { #expect(f.scene.track?.status == 67 && key == 574) }
                if t == release + 8 { #expect(key == 568 && f.scene.phase == .lowering) }
                if t == release + 9 { #expect(f.scene.phase == .lowered) }
                for sound in f.scene.sounds {
                    if sound.sample == .attack(.blaster) {
                        #expect(sound.sample.id == 1299 && sound.gain == 48 && sound.sample.trim == -40)
                        events.append(t)
                    }
                    #expect(sound.sample != .impact(.blaster))
                }
            }
            let shots = locked ? [15, 24, 33, 42, 51] : [17, 25, 34, 43, 52]
            #expect(events == (hold ? shots : [shots[0]]), "\(events)")
        }
    }
    for (mask, yaw, speed) in [(1, 0, 5734), (2, 0, 4710), (8, 490, -2022), (9, 370, 5734), (10, 3779, 4710)] {
        var f = RangeFixture(distance: 25)
        f.tap(.select(.blaster))
        f.scene.key(.aim, down: true)
        for t in 1...19 {
            f.scene.tick(
                CombatStep(vCount: 625), player: &f.player, controls: t >= 13 ? motorControls(mask) : [],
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
    let ray = GunRay(origin: [0, 0.5, 0], yaw: 0, pitch: 1024)
    let gun = try #require(Weapon.blaster.gun)
    #expect(gun.row == 35 && gun.range == 15 && gun.inaccuracy == 0 && gun.pellets == 1)
    #expect(gun.bloodSize == 2 && gun.shock == 0)
    for (seed, list, miss, hit, green) in [
        (UInt32(1514), [185950, 557850, 1804410], UInt32(2009435163), UInt32(3052196542), UInt32(1778080517)),
        (UInt32(17), [187950, 563850, 1705409], UInt32(1973856974), UInt32(1276228565), UInt32(3066622768)),
    ] {
        let dark = seed == 17
        for color in BlasterColor.allCases {
            for z: Float in [dark ? 2 : 8, 16] {
                let body = BodyVolume(center: [0, 0.5, -z], bottom: 0, top: 1, radius: 0.4)
                let trace = CombatTrace(bodies: [body], collision: arena)
                let victim = ShotTarget(deltaQ12: [0, 0, Int(z * 4096)], fallen: dark)
                var stream = CombatRandom(seed: seed, recording: true)
                var impacts = [Int]()
                let hits = stream.fire(
                    weapon: .blaster, ray: ray, aimTime: dark ? 8192 : 0,
                    target: victim, trace: trace, dark: dark, blaster: color
                ) { i, _, _ in
                    impacts.append(i)
                }
                if z == 16 {
                    #expect(stream.seed == miss && hits.isEmpty && impacts.isEmpty)
                } else {
                    #expect(hits.count == 1 && impacts == [0])
                    #expect(hits.first?.damage == list[color.rawValue] && hits.first?.impulse == .zero)
                    #expect(stream.seed == (color == .green ? green : hit))
                    let expected: [CombatRandom.Caller] =
                        color == .green
                        ? [.spread, .radius, .angle, .blaster, .damage] : [.spread, .radius, .angle, .damage]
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
    for extra in [false, true] {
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
        let bodies = d.map { [BodyVolume(center: [0, 1, -$0 - 0.25], bottom: 0, top: 2, radius: 0.25)] } ?? []
        return BlasterBeam(
            muzzle: [0, 1, 0], player: .zero, yaw: yaw, pitch: pitch, color: .yellow,
            trace: CombatTrace(bodies: bodies, collision: wall ?? arena))
    }
    let empty = beam()
    #expect(empty.count == 16 && empty.contact == nil && empty.color == .yellow)
    #expect(empty.point(0) == [0, 1, 0] && empty.point(1) == [0, 1, -0.9375])
    #expect(empty.point(16) == [0, 1, -15])
    #expect(beam(yaw: 210, pitch: 1235).vector == [18443, -19545, 55244])
    // Collision_HitAlphaGet produces Q12 1091...1094. A mathematical
    // entry at 4 m lands one Q8 unit short after multiplying by 3840.
    for (entry, contact, count) in [(1023, 1022, 4), (1024, 1023, 4), (1025, 1024, 5), (1026, 1025, 5)] {
        let hit = beam(Float(entry) / 256)
        #expect(hit.contact == .actor(0) && hit.count == count)
        #expect(hit.point(count) == [0, 1, -Float(contact) / 256])
        if count == 5 { #expect(hit.point(4) == [0, 1, -3.75]) }
    }
    let wall = try combatStreet(walls: [StreetBarrier(start: [-3, -2], end: [3, -2], radius: 0, height: 2)])
    let blocked = beam(4, wall: wall)
    guard case .street = blocked.contact else {
        Issue.record("Ray passed through the wall")
        return
    }
    #expect(blocked.count == 3 && blocked.point(3) == [0, 1, -2])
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
        (PoseSample(frame: 574), 0, SIMD3<Float>(16, -353, 55), SIMD3<Float>(16, -370, 145)),
        (PoseSample(frame: 575, next: 576, fraction: 3240 / 4096), 211, [5, -373, 46], [-3, -408, 130]),
    ] {
        let grip = assets[.blaster].anchors(
            hero: assets.hero, locomotion: sample, upper: sample, position: .zero,
            heading: 0, pitch: Float(pitch) * .pi / 2048, yaw: 0)
        #expect(grip.hand * [256, -256, -256] == hand)
        #expect(grip.tip * [256, -256, -256] == tip)
    }
    var world = World(map: try disc.map(.opening, loadStory: false), combatAssets: assets)
    world.setUnlimitedAmmunition(false)
    for color in BlasterColor.allCases {
        var prior: [CombatSound]?
        world.reset(combatRules: CombatRules(blasterColor: color))
        for hz in [120, 30] {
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
                let render = f.player.interpolated(from: last, fraction: 0.5, step: 1.0 / 120).sample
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
