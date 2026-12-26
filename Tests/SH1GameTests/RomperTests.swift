import Foundation
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test(.needsDisc)
func combatRomperAssets() throws {
    let disc = try TestDisc.library()
    let bank = try RomperAssets(disc)
    #expect(bank.model.name == "JACK")
    #expect(bank.model.frameCount == 163 && bank.model.jointCount == 16)
    // PAL overlay pairs 1...21, independent reads from +0x2339c.
    var check: UInt32 = 0
    for m in RomperMotion.allCases {
        let t = bank.tracks[m]
        for x in [m.rawValue, t.keys.lowerBound, t.keys.upperBound, t.link, t.rate, t.next?.rawValue ?? -1] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
        }
    }
    #expect(check == 0x924d8938 && bank.tracks[.walk].keys == 147...162)
    #expect(bank.tracks[.release].next == .recover && bank.tracks[.recover].next == .crouch)
    let map = try disc.file("VIN/MAP2_S02.BIN")
    for offset in [0x1c8, 0x1d15c, 0x1e8dc, 0x1e914, 0x1f048, 0x1f04c, 0x1f0e4, 0x1f5c0, 0x23670, 0x1fb50] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try RomperAssets.validate(mutated) }
    }
    for offset in [0x233bc, 0x23430, 0x235c8, 0x2364e] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) {
            try EnemyTracks<RomperMotion>(mutated, at: 0x2339c, frames: 163)
        }
    }
}

@Test(.needsDisc)
func combatRomperHull() throws {
    // EUR Romper_CollisionUpdate + Chara_CollisionShapeOffsetsUpdate.
    // Once rows link at the terminal key. Loop rows include that key.
    let assets = try RomperAssets(TestDisc.library())
    let expected: [UInt32] = [
        0x9cb39507, 0xc7107b37, 0xfec8e57e, 0x256e95a4, 0x01550be7, 0xc7feeab9,
        0xf620293f, 0x70b58ed0, 0x2e513203, 0x25c9788b, 0x5ea82cf3, 0xfaa58511,
        0xa85b2fbc, 0xfda85ce2, 0xea0b5c5c, 0x69adb611, 0x04a8b080, 0x70d2f4c7,
        0xc79d7960, 0xc79d7960, 0xb9ca8020,
    ]
    var count = 0
    for motion in RomperMotion.allCases {
        let t = assets.tracks[motion]
        var check: UInt32 = 0
        for active in [false, true] {
            let stop = active ? t.keys.upperBound + (t.next == nil ? 1 : 0) : t.keys.lowerBound + 1
            for key in t.keys.lowerBound..<stop {
                for alpha in stride(from: 0, to: 4096, by: 1001) {
                    let hull = RomperHull(motion, active: active, frame: key, fraction: alpha, assets: assets)
                    let cylinder = ActorCylinder(position: .zero, yaw: (key * 17 + alpha) & 4095, shape: hull.shape)
                    let box = try #require(cylinder.inner)
                    let c = CombatSpace.native(box.center)
                    let o = CombatSpace.native([cylinder.point.x, 0, cylinder.point.y])
                    let q = GroanerMovement.q
                    let row = [
                        hull.keepsAttack ? 1 : 0, -q(box.top), -q(cylinder.bottom), -q(box.bottom), c.y,
                        q(cylinder.radius), q(box.radius), c.x, c.z, o.x, o.z,
                    ]
                    for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                    count += 1
                }
            }
        }
        #expect(check == expected[motion.rawValue - 1], "JACK collision, motion \(motion)")
    }
    #expect(count == 1170)
}

// MAP2_S02 playback and both native drive tables. Feed four seconds
// to each incoming status at each rate. Compare keys, transforms,
// remapped phase, post-landing speed, takeoff impulses and group flags.
@Test(.needsDisc)
func combatRomperClock() throws {
    let assets = try RomperAssets(TestDisc.library())
    let expected: [UInt32] = [
        0xa9086b8c, 0x96dfe8ea, 0xc97ea0c5, 0x8f159ef8, 0xa255693b, 0x8f19c853,
        0x47a48589, 0x35f6eddf, 0xea6b5462, 0xfe4e3a1a, 0x38d4cc14, 0x230ea128,
        0xde103cc2, 0x571cfabf, 0x407130f6, 0x29b417ae, 0x02bad6b8, 0x672f9e57,
        0xfd993ed6, 0x386926ea, 0xaaa36c7f, 0x830955f5, 0xd0e4cbc8, 0x193433e7,
        0x0ef07bb1, 0x679f57c3, 0x1cb3af19, 0x6727f102, 0x7d58eb24, 0xc9fefcdc,
        0x4f595823, 0x354a37ea, 0x7432696a, 0x41c6ca7f, 0x9d525e6a, 0x218eba20,
        0xfc7f4d64, 0x82435f42, 0x885c0648, 0xd86cd94f, 0xaf65c57b, 0x41170bf6,
        0xac18eae1, 0xa8b689e0, 0xb68ccbbd, 0x4568e93b, 0x00a5f4d9, 0xc8d3127a,
        0x711c4e1b, 0x19c8cf17, 0x4cc85455, 0x540360dc, 0x6a900fe1, 0x634ac420,
        0x0041cda0, 0xb7763afc, 0x8a77cde5, 0xf1656660, 0xe2e70b61, 0x720077e5,
        0x850b3361, 0x63295804, 0x0d91b05b, 0x5c9dd490, 0x5b2ed141, 0xa037e2bc,
        0x959fc165, 0x93b10fc0, 0x4db81628, 0xeaf780a8, 0x7dfdb03e, 0x53dde039,
        0xba956099, 0x33a414e0, 0x3e2068e0, 0x8e683803, 0xd61300e0, 0x5ca9d93a,
        0xc98cf568, 0xf6cc0485, 0x2cd38f0b, 0xb96bdec4, 0x0ecbecda, 0xf9ccae18,
    ]
    for hz in [25, 120] {
        for status in 2...43 {
            let m = try #require(RomperMotion(rawValue: status / 2))
            var a = RomperControl(yaw: 0, assets: assets)
            a.control = m == .miss ? .leap : m == .walk ? .wander : .chase
            a.locked = true
            a.entry = m == .creep ? 2 : m == .startRun ? (status == 38 ? 18 : 7) : 0
            if status % 2 == 0 {
                a.clock.link(m)
            } else {
                a.clock = RomperPlayback(m, tracks: assets.tracks)
                if status == 39 { a.clock.resume(.startRun, time: 116 * 4096) }
            }
            var check: UInt32 = 0
            for tick in 0..<(hz * 4) {
                let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                a.yaw = (tick % 90 < 45 ? tick : 90 - tick) * 17
                if a.clock.active {
                    switch a.clock.motion {
                    case .walk: a.walkCycle(assets)
                    case .run, .turnRight, .turnLeft: a.runCycle(assets)
                    case .creep: a.speed = 6000 + tick * 37
                    default: break
                    }
                }
                if tick % 10 == 0 { a.fallSpeed = 0 }
                a.animate(delta: dt, assets: assets)
                let clock = a.clock
                let sample = clock.sample
                let state = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                let data = [
                    a.control.rawValue, state, clock.time, clock.key, clock.alpha, sample.frame, sample.next,
                    Int(sample.fraction * 4096), a.speed, a.fallSpeed, a.phase, a.drive, a.entry, a.runRate,
                    a.twist, a.locked ? 1 : 0, a.locked ? 3 : 0,
                ]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == expected[(hz == 25 ? 0 : 42) + status - 2])
        }
    }
}

@Test func combatRomperContacts() throws {
    // EUR 54 is a grab with zero initial damage. Exhaustive positive Z
    // sweeps with the native default box, side offset, height limits
    // and CharaCollisionState_Ignore. Hash includes each point.
    let street = try combatStreet()
    let expected: [UInt32] = [0x7e3d8cd6, 0x584b8fba, 0xb9d894ef, 0xb10b8df2, 0, 0]
    #expect(RomperGrab.attack.rawValue == 54 && RomperGrab.attack.damage == 0)
    for k in 0..<6 {
        let y = [-3276, -3276, 0, -6800, -8191, -8192][k]
        var check: UInt32 = 0
        for z in 0..<8192 {
            let actor = CombatSpace.world([k == 1 ? 900 : 0, 0, z])
            let target: BodyVolume? = k == 5 ? nil : .harry(actor)
            var sweep = MeleeSweep()
            let grab = RomperGrab(key: 5, yaw: 0, audible: true)
            let hit = grab.contact(&sweep, from: [0, y, 0], eye: [0, 1, 0], player: target, collision: street)
            let p = CombatSpace.native(hit ?? .zero)
            for x in [hit == nil ? 0 : 1, p.x, p.y, p.z] {
                check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
            }
        }
        #expect(check == expected[k], "Grab contact row \(k)")
    }
}

// ae9ba34 EUR Romper_ControlJump, Combat_AttackPerform, Combat_AttackCleanup and the leap clip.
// Isolated with an exact 25 or 120 Hz schedule in Q12 from the link into the leap. Harry stands
// still ahead. Row 54 of weapon_data.c starts at key 3 and lasts two keys, so every update on keys
// 5 and 6 of the leap checks for him. Bring him into reach on each tick in turn: the grab lands on
// the first check from then on.
@Test(.needsDisc, arguments: [(25, 9...12), (120, 37...56)])
func combatRomperGrabChecks(hz: Int, checks: ClosedRange<Int>) throws {
    let assets = try RomperAssets(TestDisc.library())
    let street = try combatStreet()
    let near = BodyVolume.harry(CombatSpace.world([0, 0, 2048]))
    let far = BodyVolume.harry(CombatSpace.world([0, 0, 40960]))

    for arrival in 0...(checks.upperBound + 1) {
        var leap = RomperControl(yaw: 0, assets: assets)
        leap.clock = RomperPlayback(.run, tracks: assets.tracks, key: 119)
        leap.clock.link(.leap)
        leap.control = .leap
        leap.speed = 11000
        var sweep = MeleeSweep()
        var landed: Int?

        for tick in 0..<(hz * 2) where landed == nil && leap.clock.motion == .leap {
            let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz
            let grab = leap.leap(from: .zero, to: RomperTarget(point: [0, 0, 10500]), delta: delta)
            let point = grab?.contact(
                &sweep, from: .zero, eye: [0, 1, 0], player: tick < arrival ? far : near, collision: street)
            if point != nil { landed = tick }
            leap.animate(delta: delta, assets: assets)
        }
        #expect(landed == (arrival > checks.upperBound ? nil : max(arrival, checks.lowerBound)))
    }
}

// EUR controls 5, 10 and 11. Inject the attack result and a flat floor.
// The final case constrains Harry's X displacement to 100 Q12 units.
// Compare movement, status, both destinations, drain, blood and group
// flags through nine seconds, including the 9 -> 21 -> 12 recovery.
@Test(.needsDisc)
func combatRomperJump() throws {
    let assets = try RomperAssets(TestDisc.library())
    let expected: [UInt32] = [
        0x75f75411, 0xf494485c, 0xe795dfc7, 0xa7b8c034, 0xed6d509f,
        0xb781b057, 0xb781b057, 0xed6d509f, 0xe8ef4669, 0xb62609d7,
        0x950c6182, 0x0ef3fd95, 0x649d8d98, 0x5536fd56, 0x820274a3,
        0x63d8b984, 0x63d8b984, 0x820274a3, 0xd3a055e3, 0xe4edd467,
    ]
    for hz in [25, 120] {
        for i in 0..<10 {
            let yaw = [0, 192, -305, 412, 0, 0, 0, 0, 0, 133][i]
            var a = RomperControl(yaw: yaw, assets: assets)
            a.clock = RomperPlayback(.run, tracks: assets.tracks, key: 119)
            a.clock.link(.leap)
            a.speed = 11000
            a.control = .leap
            a.locked = true
            let x = [0, 800, -1000, 2500, 0, 0, 0, 0, 0, -2533][i]
            let target = RomperTarget(
                point: [x, 0, i == 8 ? 5100 : 10500],
                yaw: [0, 1302, 2094, -1954, -1024, -1023, -3072, -3071, 2048, -1800][i],
                heading: i == 2 ? 712 : -265, speed: i == 2 ? 4300 : (i == 3 ? 8100 : 0),
                floor: i == 3 ? -740 : 0)
            var p = SIMD3<Int>.zero
            var random = CombatRandom()
            var check: UInt32 = 0
            for tick in 0..<(hz * 9) {
                let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                var id = 0, sound = 0
                var drain: RomperDrain?
                switch a.control {
                case .leap:
                    if let grab = a.leap(from: p, to: target, delta: dt) {
                        id = RomperGrab.attack.rawValue
                        sound = grab.audible ? 1403 : 0
                        if i != 0 && (i != 8 || grab.key == 6) {
                            a.catchPlayer(from: p, player: target) { q in
                                i == 9 ? [x + max(-100, min(q.x - x, 100)), q.y] : q
                            }
                        }
                    }
                case .pin:
                    let holding = tick <= hz * (i == 8 ? 1 : 3)
                    drain = a.pin(at: p, holding: holding, delta: dt, random: &random)
                case .release: a.release(random: &random)
                default: break
                }
                let offset = a.travel(delta: dt, gravity: (dt * 40141) >> 12)
                let move = CombatMove(offset: offset, height: 0, material: 1)
                p = a.integrate(at: p, move: move, playerHeight: 0, delta: dt)
                a.animate(delta: dt, assets: assets)
                let state = a.clock.motion.rawValue * 2 + (a.clock.active ? 1 : 0)
                let spot = a.pinTarget ?? .zero
                let blood = drain?.point ?? .zero
                let data = [
                    a.control.rawValue, state, a.clock.time, a.speed, a.fallSpeed, a.yaw, p.x, p.y, p.z,
                    a.heading, a.target.x, a.target.y, a.holdTime, a.brake, spot.x, spot.y,
                    drain?.damage ?? 0, blood.x, blood.y, blood.z, id, sound,
                    a.shouted ? 1 : 0, a.abovePlayer ? 1 : 0, a.drainReady ? 1 : 0,
                    a.locked ? 1 : 0, a.locked ? 3 : 0, Int(random.seed),
                ]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == expected[(hz == 25 ? 0 : 10) + i])
        }
    }
}

@Test(.needsDisc)
func combatRomperLock() throws {
    // EUR Romper_Control_3 uses distance to the remembered target, but
    // relative height and angle to the current player for the jump.
    let assets = try RomperAssets(TestDisc.library())
    func start(
        _ range: Int = 8192, yaw: Int = 0, height: Int = 0,
        available: Bool = true, falling: Bool = false, cooldown: Bool = false
    ) -> Bool {
        var a = RomperControl(yaw: yaw, assets: assets)
        a.control = .chase
        a.cooldown = cooldown
        a.fallSpeed = falling ? 1 : 0
        a.tryLeap(player: [0, height, 8192], distance: range, available: available)
        if a.locked {
            #expect(a.control == .leap && a.clock.motion == .leap && !a.clock.active && a.cooldown)
        }
        return a.locked
    }
    #expect(start(1229) && start(13106))
    #expect(!start(1228) && !start(13107))
    #expect(start(yaw: -340, height: -4095) && start(yaw: 340, height: 4914))
    #expect(!start(yaw: -341) && !start(yaw: 341))
    #expect(!start(height: -4096) && !start(height: 4915))
    #expect(!start(available: false) && !start(falling: true) && !start(cooldown: true))
}

// EUR player_control.c states 37...44 with Player_ReceiveDamage, the
// protection timer and anim.c, compiled whole from ae9ba34 and driven
// through ReceiveDamage, LogicUpdate and AnimUpdate with PAL MAP2_S02
// rows 7–14. Stubs: input, sound, vibration, bone matrices, a rounded
// sine and a floored square root. JACK's landing clock is scripted from
// his row 3, one update ahead of Harry. At 120 Hz the fixed amounts per
// update (turn, approach, input) apply on PAL polls. `ticks` counts the
// updates until control returns, an ordinary reaction, death or game over.
private struct PinReplay {
    var side = PlayerPin.Side.front
    var difficulty = CombatDifficulty.normal
    var press = 0  // one press every so many polls, 0 for none
    var opening = 0  // damage that arrives with the grab
    var drain: (poll: Int, damage: Int)?  // repeats every 23 polls of the hold
    var leaves: Int?  // poll that moves the Romper out of reach
    var hit: (poll: Int, damage: Int)?
    var yaw = 0, captor = 0
    var spot = SIMD2<Int>.zero

    static let cases = [
        Self(press: 4, yaw: 130, captor: 2000, spot: [700, -333]),
        Self(side: .back, press: 4, yaw: -90, captor: 64, spot: [-204, 205]),
        Self(difficulty: .easy, press: 2, yaw: 2047, captor: 300, spot: [1000, 1200]),
        Self(
            side: .back, difficulty: .easy, press: 3, drain: (25, 30011), yaw: -2048, captor: -1030, spot: [-900, 206]),
        Self(difficulty: .hard, press: 3, drain: (30, 35000), yaw: 512, captor: -1535, spot: [40, -80]),
        Self(side: .back, difficulty: .hard, press: 2, drain: (30, 47513), yaw: 1000, captor: 1999, spot: [333, 444]),
        Self(drain: (60, 38000), leaves: 75, captor: 1024),
        Self(side: .back, opening: 307200, drain: (50, 40960), captor: 1023, spot: [-1, 1]),
        Self(difficulty: .hard, press: 5, opening: 212992, drain: (50, 40960), yaw: 300, captor: 2348, spot: [900, 0]),
        Self(hit: (9, 409600), yaw: -700, captor: 1400, spot: [0, 600]),
        Self(side: .back, press: 2, hit: (48, 20480), yaw: 77, captor: 177, spot: [0, -600]),
        Self(opening: 368640, drain: (50, 40960), leaves: 80, yaw: 900, captor: -1100, spot: [205, 0]),
        Self(side: .back, press: 1, yaw: -1500, captor: -700, spot: [4096, -4096]),
        Self(press: 4, hit: (110, 20480), yaw: 130, captor: 2000),
        // Out of reach while the first link of the hold still runs.
        Self(leaves: 13, yaw: 130, captor: 2000),
        Self(side: .back, leaves: 14),
    ]

    func run(hz: Int) throws -> (ticks: Int, check: UInt32) {
        var injury = PlayerInjury(difficulty: difficulty, location: .town)
        injury.contact(opening, from: 2)
        injury.grab(from: 2, .ground)
        var placement = PlayerPin.Placement(point: [5000, -7000], yaw: yaw)
        let spot = placement.point &+ self.spot
        var point = spot &+ [100, -200]
        var speed = 777, polls = 0, phase = 0
        var blend = 15 * (4096 / hz), clock = 6 * 4096
        var last: PlayerPin?
        var check: UInt32 = 0

        for tick in 0..<(hz * 14) {
            let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
            phase += 25
            let poll = phase >= hz
            if poll {
                phase -= hz
                polls += 1
            }
            if poll && polls == leaves { point.x += 2700 }
            if poll, injury.held, let drain, polls >= drain.poll, (polls - drain.poll) % 23 == 0 {
                injury.contact(drain.damage, from: 2, attack: 55)
            }
            if poll, let hit, polls == hit.poll { injury.contact(hit.damage, from: 2) }

            let step = CombatStep(delta: dt, control: poll ? polls * 4096 / 25 - (polls - 1) * 4096 / 25 : 0)
            let cue = injury.receive(heading: captor - placement.yaw, changingGait: false)
            var state = injury.dead ? 8 : 24
            if let pin = injury.pin {
                if pin.expired(health: injury.health) { return (tick + 1, check) }
                _ = injury.advance(delta: dt)
                let captor = PlayerPin.Captor(point: point, yaw: captor, time: clock, spot: spot)
                let outcome = injury.struggle(
                    step, captor: captor, placement: &placement,
                    pressed: press > 0 && polls % press == 0)
                if outcome.stopsCaptor { speed = 0 }
                last = injury.pin ?? pin
                state = injury.pin.map { 37 + $0.stage.rawValue * 2 + $0.side.rawValue } ?? 0
                #expect(outcome.finished == (state == 0))
            } else if state == 24 {
                #expect(injury.animation?.clip.keys == 718...732)
            }

            let now = try #require(last)
            let body = state == 0 ? .standing : now.body
            let active = now.playback.active
            let row = [
                state, active ? 1 : 0,
                active ? now.playback.clip.keys.lowerBound * 4096 + now.playback.time : 0,
                active ? 0 : now.playback.blend, placement.yaw & 4095, placement.point.x, placement.point.y,
                injury.health, body.outer, body.inner, body.offset.x, body.offset.y, now.struggle, now.fade,
                injury.protection ?? -1, injury.held ? 1 : 0, speed, cue ? 1 : 0,
            ]
            for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            if state < 37 { return (tick + 1, check) }

            if blend < 4096 {
                blend += 15 * dt
                if blend >= 4096 { clock = 8 * 4096 }
            } else {
                clock += 15 * dt
            }
        }
        return (hz * 14, check)
    }
}

@Test func combatRomperPin() throws {
    let expected: [Int: [(Int, UInt32)]] = [
        25: [
            (131, 0x3aa1a6bc), (147, 0x3326e9aa), (101, 0xd2244203), (111, 0x23a2813d), (136, 0x3fb9a94d),
            (131, 0x50256d40), (154, 0xa11557b2), (190, 0xea39afc4), (167, 0x741daf6a), (9, 0x7ad620cf),
            (117, 0x3a494b0f), (81, 0xde15c302), (102, 0x2231d01d), (110, 0x1446224d), (91, 0x850704a5),
            (89, 0x37b26e7a),
        ],
        120: [
            (615, 0xcc5bb33a), (694, 0x004f55fd), (471, 0xc2aaf0bc), (521, 0x7322177e), (639, 0x84528fd9),
            (618, 0xa9d052aa), (726, 0x3c532074), (911, 0x2beba60c), (801, 0x2fe42ef7), (44, 0xf0531989),
            (550, 0xf51f055a), (385, 0xff8a0994), (478, 0xb4d8de45), (528, 0x3d862960), (423, 0x55c16fa9),
            (416, 0xd220fc7e),
        ],
    ]
    for hz in [25, 120] {
        let rows = try #require(expected[hz])
        #expect(rows.count == PinReplay.cases.count)
        for (i, q) in PinReplay.cases.enumerated() {
            let result = try q.run(hz: hz)
            #expect(result.ticks == rows[i].0 && result.check == rows[i].1, "Pin \(i) at \(hz) Hz")
        }
    }
}

@Test func combatRomperEntry() {
    // player_control.c 7216–7240 splits the sides at 90 and 270 degrees.
    func grabbed(_ heading: Int) -> PlayerPin.Side? {
        var injury = PlayerInjury(location: .town)
        injury.grab(from: 0, .ground)
        let cue = injury.receive(heading: heading, changingGait: false)
        #expect(!cue && injury.health == 409600 && injury.held)
        return injury.pin?.side
    }
    #expect(grabbed(1023) == .back && grabbed(1024) == .front)
    #expect(grabbed(3071) == .front && grabbed(3072) == .back && grabbed(-1024) == .back)

    // A walk-to-run link keeps the grab for the next update. A torso
    // reaction drops it, so the Romper finds nobody to hold.
    var injury = PlayerInjury(location: .town)
    injury.grab(from: 0, .ground)
    _ = injury.receive(heading: 2048, changingGait: true)
    #expect(injury.held && injury.pin == nil)
    _ = injury.receive(heading: 2048, changingGait: false)
    #expect(injury.pin?.side == .front)
    var hurt = PlayerInjury(location: .town)
    hurt.contact(4096, from: 1)
    _ = hurt.receive(heading: 2048, changingGait: false)
    hurt.grab(from: 0, .ground)
    _ = hurt.receive(heading: 2048, changingGait: false)
    #expect(!hurt.held && hurt.pin == nil && hurt.reacting)

    // Lines 1660–1700. Mashing thresholds in Q12 seconds of input.
    let limits = CombatDifficulty.allCases.map {
        [PlayerPin.threshold(.ground, .front, $0), PlayerPin.threshold(.ground, .back, $0)]
    }
    #expect(limits == [[800, 1200], [1600, 2400], [2400, 3600]])

    // The cylinder slides along native Z, which the renderer negates.
    let body = PlayerPin.Body(outer: 1024, inner: 0, offset: [2048, -4096])
    let solid = ActorCylinder.harry([1, 2, 3], pinned: body)
    #expect(solid.point == [1.5, 4] && solid.radius == 0.25 && solid.bottom == 2)
    #expect(solid.inner?.radius == 0 && solid.inner?.center.x == 1 && solid.inner?.center.z == 3)
}

@Test func combatRomperStruggle() {
    // Lines 8581–8587 and 8656 read `clicked`. A held button counts once.
    var input = StruggleInput()
    func buttons(
        _ controls: Set<Control> = [], aim: Bool = false, run: Bool = false,
        action: Bool = false
    ) -> Set<StruggleInput.Button> {
        StruggleInput.buttons(controls: controls, aim: aim, run: run, action: action)
    }
    func poll(_ buttons: Set<StruggleInput.Button>, _ poll: Bool = true) -> Bool { input.sample(buttons, poll: poll) }
    #expect(poll(buttons([.left])) && !poll(buttons([.left])))
    #expect(poll(buttons([.left, .stepRight], aim: true)) && !poll(buttons(aim: true)))
    #expect(poll(buttons(aim: true, run: true)) && poll(buttons(action: true)) && !poll(buttons()))
    #expect(!poll(buttons([.farView])))
    // A tap that ends between two polls still counts, once.
    #expect(!poll(buttons([.forward]), false) && !poll(buttons(), false))
    #expect(poll(buttons()) && !poll(buttons()))
}

// PAL MAP2_S02 +0x216f4 rows 7–14, +0x214e4 records 90–105 and
// independent checksums of the matching HB_M2S02 keys, 156 bytes each.
@Test(.needsDisc)
func combatRomperHarry() throws {
    let disc = try TestDisc.library()
    let bank = try RomperAssets(disc).harryBank
    let rows: [(ClosedRange<Int>, UInt32)] = [
        (805...811, 0xda6060db), (812...825, 0x440918bd), (826...832, 0xeb084e7d), (833...846, 0x85cf7196),
        (847...873, 0x3704d72f), (874...900, 0x5181469d), (901...918, 0x47b3591b), (919...934, 0x87979e06),
    ]
    for (keys, expected) in rows {
        let bytes = bank[((keys.lowerBound - 676) * 156)..<((keys.upperBound - 675) * 156)]
        #expect(bytes.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) } == expected)
    }
    let map = try disc.file("VIN/MAP2_S02.BIN")
    for offset in [
        0x38, 0x3c, 0x2172c, 0x2172e, 0x21736, 0x2176a, 0x215c4, 0x215cc, 0x215d2, 0x215d8, 0x215f4, 0x215f8, 0x216b2,
    ] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try RomperAssets.validatePin(mutated) }
    }
}

// Both sides of the hold together, from the catch to the escape. Harry's
// landing follows JACK's previous key, and JACK lets go on the first
// update after the one that ends the struggle.
@Test(.needsDisc)
func combatRomperHold() throws {
    let assets = try RomperAssets(TestDisc.library())
    for hz in [25, 120] {
        for back in [false, true] {
            var jack = RomperControl(yaw: 0, assets: assets)
            jack.clock = RomperPlayback(.leap, tracks: assets.tracks)
            jack.speed = 6000
            var p = SIMD3<Int>(0, -600, 0)
            var placement = PlayerPin.Placement(point: [100, 1400], yaw: back ? 0 : 2048)
            var injury = PlayerInjury(location: .town)
            var random = CombatRandom()
            jack.catchPlayer(from: p, player: RomperTarget(point: [100, 0, 1400], yaw: placement.yaw)) { $0 }
            injury.grab(from: 0, .ground)

            var stages: [PlayerPin.Stage] = []
            var drains = 0, phase = 0, polls = 0
            var ended: Int?, released: Int?
            for tick in 0..<(hz * 8) {
                let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                phase += 25
                let poll = phase >= hz
                if poll {
                    phase -= hz
                    polls += 1
                }
                let incoming = jack.clock
                _ = injury.receive(heading: jack.yaw - placement.yaw, changingGait: false)
                _ = injury.advance(delta: dt)
                if injury.pin != nil {
                    let captor = PlayerPin.Captor(
                        point: [p.x, p.z], yaw: jack.yaw, time: incoming.time,
                        spot: jack.pinTarget ?? placement.point)
                    _ = injury.struggle(
                        CombatStep(delta: dt, control: poll ? 164 : 0), captor: captor,
                        placement: &placement, pressed: polls >= 50 && polls % 2 == 0)
                }
                if let pin = injury.pin {
                    if stages.last != pin.stage { stages.append(pin.stage) }
                    if pin.stage == .landing && pin.playback.active && pin.playback.time > 0 {
                        #expect(pin.side == (back ? .back : .front))
                        #expect((0...1).contains(pin.playback.time / 4096 - (incoming.time / 4096 - 8)))
                    }
                    if pin.stage == .held && pin.playback.active {
                        #expect(placement.point == jack.pinTarget && placement.yaw == (back ? 0 : 2048))
                    }
                    if pin.stage == .released && ended == nil { ended = tick }
                }

                switch jack.control {
                case .pin:
                    if let drain = jack.pin(at: p, holding: injury.held, delta: dt, random: &random) {
                        injury.contact(drain.damage, from: 0, attack: 55)
                        drains += 1
                    }
                    if jack.control == .release { released = tick }
                case .release: jack.release(random: &random)
                default: break
                }
                let move = CombatMove(
                    offset: jack.travel(delta: dt, gravity: (dt * 40141) >> 12), height: 0, material: 1)
                p = jack.integrate(at: p, move: move, playerHeight: 0, delta: dt)
                jack.animate(delta: dt, assets: assets)
            }
            #expect(stages == [.landing, .held, .released, .rising])
            #expect(injury.pin == nil && !injury.held && drains > 0 && injury.health < 409600)
            #expect(released == ended.map { $0 + 1 })
        }
    }
}
