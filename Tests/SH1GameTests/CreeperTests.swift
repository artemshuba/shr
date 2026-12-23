import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func creeperDisc() throws -> Library {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    return try Library(url: URL(fileURLWithPath: path))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperAssets() throws {
    let disc = try creeperDisc()
    let bank = try CreeperAssets(disc)
    #expect(bank.model.name == "COC")
    #expect(bank.model.frameCount == 132 && bank.model.jointCount == 26)
    #expect(bank.model.triangles == 170)
    #expect(bank.model.atlas.width == 128 && bank.model.atlas.height == 128)
    #expect(bank.model.atlas.palettes == 4)
    // PAL MAP5_S00 +0x106dc. Independent little-endian reads at
    // pair offsets 28,30,8,24 and 22, sentinel pair zero skipped.
    var check: UInt32 = 0
    for m in CreeperMotion.allCases {
        let t = bank.tracks[m]
        for x in [m.rawValue, t.keys.lowerBound, t.keys.upperBound, t.link, t.rate, t.next?.rawValue ?? -1] {
            check = check &* 31 &+ UInt32(truncatingIfNeeded: x)
        }
    }
    #expect(check == 0x6c2d0bce)
    #expect(bank.tracks[.windup].next == .attack && bank.tracks[.attack].next == .recover)
    #expect(bank.tracks[.attack].keys == 4...14 && bank.tracks[.recover].next == .walk)
    let map = try disc.file("VIN/MAP5_S00.BIN")
    for offset in [0x1c4, 0xa2ec, 0xc0b0, 0xbb08, 0xbb2c, 0x15d0, 0xa9dc, 0xc13c, 0xc234, 0xc3e0] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try CreeperAssets.validate(mutated) }
    }
    #expect(throws: FormatError.self) { try CreeperAssets.validate(map.prefix(0x1091c + 30 * 20 - 1)) }
    var mutated = map
    mutated[0x106dc + 2 * 32 + 22] = 9
    #expect(throws: FormatError.self) { try EnemyTracks<CreeperMotion>(mutated, at: 0x106dc, frames: 132) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperClock() throws {
    let tracks = try CreeperAssets(creeperDisc()).tracks
    // ae9ba34 EUR Creeper_AnimUpdate and Anim_BlendLinear / PlayLoop /
    // PlayOnce. Original C reads the PAL rows, BonesUpdate records the
    // two source keys and interpolation. The link start is signed (−1).
    // Active rows start on the first
    // key. All blends start at idle 94. Each sequence runs at both rates.
    let expected: [UInt32] = [
        0x8cdb8f30, 0x98ccbea6, 0xe9fdad5f, 0x9b6b8289, 0xf8d50913, 0xed7eb460,
        0xd3d2cdc3, 0x076b1060, 0x6184ad0a, 0xc2d093f7, 0x9c223903, 0x44c02081,
        0xa7e41c28, 0xdc0d84ab, 0x8c492f33, 0xd8cbf40e, 0xb8b55ad8, 0xf101012e,
        0xf61335ff, 0x00baf26f, 0x9c4d7601, 0x857563e6, 0x413c83eb, 0x801add8c,
        0xfe6cef9a, 0x46de4796, 0xdd22b168, 0x7f179640, 0x48439c08, 0x9903f240,
        0xefa67912, 0x54a3697c, 0x6a2d141e, 0xd1274b57,
    ]
    for status in 2...35 {
        let motion = try #require(CreeperMotion(rawValue: status / 2))
        var check: UInt32 = 0
        for frequency in [25, 120] {
            var clock = EnemyPlayback(status.isMultiple(of: 2) ? .idle : motion, tracks: tracks)
            if status.isMultiple(of: 2) { clock.link(motion) }
            for tick in 0..<96 {
                let delta = ((tick + 1) * 4096) / frequency - (tick * 4096) / frequency
                clock.advance(delta: delta, tracks: tracks)
                let row = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                let sample = clock.sample
                for v in [
                    row, clock.key, clock.time, clock.alpha, sample.frame, sample.next, Int(sample.fraction * 4096),
                ] {
                    check = check &* 31 &+ UInt32(truncatingIfNeeded: v)
                }
            }
        }
        #expect(check == expected[status - 2])
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperHull() throws {
    // EUR Creeper_CollisionUpdate with PAL rows, Collision_CharaCollisionSet
    // and Chara_CollisionShapeOffsetsUpdate. Rows 5 and 6 have no cases.
    let assets = try CreeperAssets(creeperDisc())
    let expected: [UInt32] = [
        0x998e0ce8, 0x121cd12f, 0xa23ef225, 0x293448f2, 0, 0,
        0x4ddc986e, 0x09760257, 0x5c4abe00, 0x88173659, 0x504a55c7,
        0xd3b9145d, 0x0aa15321, 0x681c2520, 0x9d64fca0, 0x4ddc986e, 0x09760257,
    ]
    var count = 0
    for motion in CreeperMotion.allCases where motion != .recoil && motion != .unused {
        let keys = assets.tracks[motion].keys
        var check: UInt32 = 0
        for active in [false, true] {
            for key in keys.lowerBound..<(active ? keys.upperBound : keys.lowerBound + 1) {
                for tag in [0, 3, 23, 33, 35] {
                    for alpha in stride(from: 0, to: 4096, by: 1001) {
                        var hull = CreeperHull(assets: assets)
                        hull.previous = tag
                        hull.update(motion, active: active, frame: key, fraction: alpha, assets: assets)
                        let cylinder = ActorCylinder(position: .zero, yaw: (key * 17 + alpha) & 4095, shape: hull.shape)
                        let box = try #require(cylinder.inner)
                        let c = CombatSpace.native(box.center)
                        let o = CombatSpace.native([cylinder.point.x, 0, cylinder.point.y])
                        let q = GroanerMovement.q
                        let row = [
                            hull.previous, -q(box.top), -q(cylinder.bottom), -q(box.bottom), c.y,
                            q(cylinder.radius), q(box.radius), c.x, c.z, o.x, o.z,
                        ]
                        for x in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                        count += 1
                    }
                }
            }
        }
        #expect(check == expected[motion.rawValue - 1], "COC collision, motion \(motion)")
    }
    #expect(count == 3350)
    var hull = CreeperHull(assets: assets)
    hull.update(.attack, active: true, frame: 9, fraction: 0, assets: assets)
    #expect(hull.strikeHeight == -655 && GroanerMovement.q(hull.shape.aim) == 737)
}

// Isolated ae9ba34 Creeper_ControlAttack, Creeper_AnimUpdate and
// Creeper_CollisionUpdate. At the Combat_AttackPerform boundary record
// every request including misses, the cue latch and the group lock.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperBite() throws {
    let assets = try CreeperAssets(creeperDisc())
    let expected: [[UInt32]] = [
        [0x06eddfa9, 0xd21391ab, 0xfa20ac17, 0x36c9e500, 0x9db54475],
        [0x0fc265a4, 0x64924deb, 0x32619c55, 0xd8a7af56, 0xd6dd8d86],
    ]
    for (row, hz) in [25, 120].enumerated() {
        for path in 0..<5 {
            var state = CreeperControl(
                mode: .attack, clock: CreeperPlayback(.walk, tracks: assets.tracks),
                yaw: [0, 371, -371, -90, 105][path], limit: 8600, speed: 3200)
            state.clock.link(.windup)
            var hull = CreeperHull(assets: assets)
            let player = SIMD3<Int>(0, path == 3 ? 512 : 0, path == 0 ? 1536 : 2300)
            var times: [Int] = [], release = -1, sounds = 0
            var check: UInt32 = 0
            for tick in 0..<(hz * 2) {
                let delta = ((tick + 1) * 4096) / hz - (tick * 4096) / hz
                let bite = state.bite(
                    from: .zero, at: player, strikeHeight: hull.strikeHeight,
                    floor: 0, playerFloor: 0, blocked: path == 4 && tick * 10 >= hz,
                    delta: delta, findHeading: { 0 })
                if let bite {
                    times.append(tick)
                    if bite.audible { sounds += 1 }
                }
                state.clock.advance(delta: delta, tracks: assets.tracks)
                hull.update(state.clock, assets: assets)
                let clock = state.clock
                let status = clock.motion.rawValue * 2 + (clock.active ? 1 : 0)
                let data = [
                    state.mode.rawValue, status, clock.time, state.speed, state.yaw,
                    bite != nil ? CreeperBite.attack.rawValue : 0, bite?.aim.yaw ?? 0,
                    bite?.aim.pitch ?? 0, bite?.origin.y ?? 0, bite?.audible == true ? 1424 : 0,
                    state.locked ? 1 : 0, state.hasAttacked ? 1 : 0,
                ]
                for x in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
                if !state.locked {
                    release = tick
                    break
                }
            }
            #expect(check == expected[row][path], "attack \(hz) Hz path \(path)")
            #expect(times == (path == 4 ? [] : Array(hz == 25 ? 15...16 : 65...73)))
            #expect(sounds == (path == 4 ? 0 : 1))
            #expect(release == (path == 4 ? [3, 12][row] : [26, 112][row]))
        }
    }
    for (distance, angle, free, result) in [
        (2047, 112, true, true), (2048, 0, true, false), (1000, 113, true, false),
        (1000, -113, true, false), (1000, -112, true, true), (500, 0, false, false),
    ] {
        var state = CreeperControl(
            mode: .walk, clock: CreeperPlayback(.walk, tracks: assets.tracks),
            yaw: angle, limit: 8600)
        let started = state.tryAttack(EnemyBearing([0, 0, distance], yaw: angle), available: free)
        #expect(started == result && state.locked == result)
    }
}

@Test func combatCreeperContacts() throws {
    // EUR attack row 53, Combat_AttackHitLineUpdate, Combat_MeleeHitCheck
    // and Combat_HitApply against the default player box. Keep the same
    // sweep for the repeated key and stop at the first contact.
    let street = try combatStreet()
    var hits = 0, errors = 0
    for z in 0..<8192 {
        let target = BodyVolume.harry(CombatSpace.world([0, 0, z]))
        var sweep = MeleeSweep()
        let bite = CreeperBite(origin: [0, -655, 0], aim: CombatAngles(yaw: 0, pitch: 1024), offset: 5, audible: true)
        let result = bite.contact(&sweep, eye: [0, 0.18, 0], player: target, collision: street)
        if (result != nil) != (z <= 2580) { errors += 1 }
        if result != nil { hits += 1 }
        if z == 1536 {
            let contact = try #require(result?.contacts.first)
            #expect(CombatSpace.native(contact.point) == [0, -655, 1434])
            #expect(result?.impulse == .zero)
            var r = CombatRandom()
            let damage = r.damageQ12(CreeperBite.attack.damage)
            #expect(damage == 24768)
            let repeatHit = bite.contact(&sweep, eye: [0, 0.18, 0], player: target, collision: street)
            #expect(sweep.finished && repeatHit == nil)
        }
    }
    #expect(errors == 0 && hits == 2581)
}

// MAP5_S00 +0xfb08, rows 7–8, and active records +0xfa08/+0xfa28.
// Independent reads of the two 15 × 156 byte HB_M5S00 clips.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperFeet() throws {
    let disc = try creeperDisc()
    let assets = try CombatAssets(disc)
    let map = try disc.file("VIN/MAP5_S00.BIN")
    for offset in [0x38, 0x3c, 0xf9f8, 0xfa10, 0xfa24, 0xfa34, 0xfb42, 0xfb4c] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try CreeperAssets.validate(mutated) }
    }
    for (heading, start) in [(0, 816), (2046, 816), (2047, 801), (2048, 801), (-1, 801), (4096, 816)] {
        let bytes = (start - 676) * 156..<(start - 676 + 15) * 156
        let key = PoseSample(frame: start, next: start + 1, fraction: 0.25)
        let bank = assets.damageBank(feet: true)
        let expected = assets.hero.vertices(
            pose: assets.hero.skeleton(
                sample: key, from: nil, blend: 1, stabilizeIdle: false,
                mapBank: try disc.file("ANIM/HB_M5S00.ANM")))
        #expect(assets.deathPositions(key, feet: true) == expected)
        #expect(assets.deathPositions(key) != expected)
        let check = bank[bytes].reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }
        #expect(check == (start == 801 ? 0x47b32bdf : 0x889b93ed))
        for hz in [25, 120] {
            var injury = PlayerInjury()
            injury.contact(24768, from: 0, sound: .beak, attack: 53)
            let delayed = injury.receive(heading: heading, changingGait: true)
            #expect(!delayed && injury.health == 409600 && !injury.footBank)
            let accepted = injury.receive(heading: heading, changingGait: false)
            #expect(accepted && injury.hurtSound == .beak && injury.health == 360064)
            #expect(injury.footBank && !injury.headReaction)
            #expect(injury.animation?.clip.keys == start...(start + 14))
            var linked = 0, last = 0
            for i in 1...hz {
                let delta = (i * 4096) / hz - ((i - 1) * 4096) / hz
                _ = injury.advance(delta: delta)
                if injury.animation?.active == true && linked == 0 { linked = i }
                if injury.animation?.complete == true { last = i }
            }
            #expect(linked == (hz == 25 ? 3 : 13))
            #expect(last == (hz == 25 ? 23 : 107))
            #expect(injury.animation == nil && !injury.footBank)
        }
    }
    // A fatal re-hit keeps the previous bank available throughout
    // the transition. A second nonfatal hit cannot restart the action.
    var life = PlayerInjury()
    life.contact(4096, from: 0, attack: 53)
    _ = life.receive(heading: 2048, changingGait: false)
    for _ in 0..<8 { _ = life.advance(delta: 164) }
    let old = try #require(life.animation?.key)
    life.contact(4096, from: 0, attack: 53)
    _ = life.receive(heading: 0, changingGait: false)
    #expect(life.animation?.key == old)
    life.contact(55 * 4096, from: 0, attack: 53)
    _ = life.receive(heading: 0, changingGait: false)
    #expect(life.footBank && life.dead && life.animation?.clip.keys == 678...713)
}

// Isolated creeper.c 144–264,586–692,708–852, Chara_MovementUpdate1
// with an unobstructed floor, bank callbacks and a recording save/pool
// sink. The damage impulse is retained for a second tick at 200 HP.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperDamage() throws {
    let assets = try CreeperAssets(creeperDisc())
    let expected: [[UInt32]] = [
        [0x3a888e92, 0xf5948d06, 0xaf4d2d2b, 0xc193f51e, 0x815bd1d5, 0x7a0dbcb0, 0x3a6ebd9b, 0x21c13794, 0xf035b09e],
        [0xbfc253e3, 0x696a08c2, 0x79d9a594, 0x3a5cb596, 0x60f4aebe, 0xa42e6ecd, 0x0a8b447b, 0x413e6912, 0x1d19b96d],
    ]
    for (row, hz) in [25, 120].enumerated() {
        for i in 0..<9 {
            var r = CombatRandom()
            let angle = [0, 900, -710, -158, 682, -683, 681, -690, 0][i]
            var a = Creeper(at: .zero, yaw: angle, difficulty: .normal, assets: assets, random: &r)
            a.state = CreeperControl(
                mode: .walk, clock: CreeperPlayback(.walk, tracks: assets.tracks),
                yaw: angle, limit: 8600, speed: 3200)
            r = CombatRandom()
            let impulse = SIMD3<Int>(i == 8 ? 29491 : (i == 5 ? 0 : 1366), i == 2 ? -2020 : 0, 128)
            let amount = (i == 4 || i == 8) ? 200 : (i == 5 ? 199 : 8)
            a.hit(amount * 4096, impulse: CombatSpace.world(impulse))
            var check: UInt32 = 0
            var stamps: [Int] = [], release = -1
            for tick in 0..<(hz * 4) {
                let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                if tick == (i < 2 ? hz : i < 4 ? hz / 5 : -1) { a.hit(4096, impulse: .zero) }
                let cue = a.receive(player: [0, 0, 2300], random: &r)
                var mark = 0
                switch a.state.mode {
                case .stunned: a.stunned(delta: dt)
                case .damage:
                    a.retire(targeted: tick < hz * 2, random: &r) { layout, _, _, _ in
                        stamps.append(tick)
                        mark = layout.rawValue
                    }
                default: Issue.record("Expected an injury control")
                }
                let offset = a.travel(delta: dt, gravity: (dt * 40141) >> 12)
                a.integrate(CombatMove(offset: offset, height: 0, material: 1))
                a.animate(delta: dt)
                if a.healthQ12 < 0 && release < 0 { release = tick }
                let key = a.clock.motion.rawValue * 2 + (a.clock.active ? 1 : 0)
                let p = a.positionQ12
                let data = [
                    a.state.mode.rawValue, key, a.clock.time, a.state.speed, a.yaw, a.heading,
                    p.x, p.y, p.z, a.fallSpeed, a.healthQ12, a.damage, a.hull.previous,
                    a.down ? 1 : 0, a.falling ? 1 : 0, cue?.rawValue ?? 0, mark > 0 ? 1 : 0, mark, Int(r.seed),
                ]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == expected[row][i], "injury \(hz) Hz path \(i)")
            let stamp = [[25, 25, 17, 17, 18, -1, -1, -1, 66], [120, 120, 75, 72, 83, -1, -1, -1, 313]][row][i]
            #expect(stamps == (stamp < 0 ? [] : [stamp]))
            #expect(release == (stamp < 0 ? -1 : hz * 2))
            #expect(a.healthQ12 == (stamp < 0 ? 20 * 4096 : -1))
        }
    }
}

// EUR Creeper_Init, ControlUpdate, movement, animation and collision.
// Original sight/hearing with controlled ray results, steering return and
// a level surface. Hash 19 independent outputs after each C update.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperRoutes() throws {
    let assets = try CreeperAssets(creeperDisc())
    let checks: [[UInt32]] = [
        [
            2927295930, 1400671426, 2383407752, 4114354018, 510095456, 1602019287,
            1646378115, 1144501248, 1481254439, 3887724306, 2612308734, 199566905,
        ],
        [
            2833002497, 4006089560, 2965895918, 722984833, 3963480858, 2052359561,
            416130681, 3395898816, 331002851, 4155580499, 1023119639, 1988217146,
        ],
    ]
    for (rate, hz) in [25, 120].enumerated() {
        for i in 0..<12 {
            var r = CombatRandom()
            let angle = [192, -255, 1054, -811][i % 4]
            let step = [3, 12, 13][i % 3]
            var a = Creeper(
                at: .zero, yaw: angle, difficulty: CombatDifficulty.allCases[i % 3],
                assets: assets, step: step, random: &r)
            var pending = 0
            var check: UInt32 = 0
            for tick in 0..<(hz * 4) {
                let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                let z = [24576, 10472, 5050, 1024, 1800, 2510, 40000, 67080, 960, 16000, 2848, 14000][i]
                var player = SIMD3<Int>(i == 0 ? 0 : 1000, 0, z)
                let old = a.positionQ12
                if i == 6 || i == 7 { player = old &+ SIMD3(0, 0, z) }
                let moves = [1, 2, 11].contains(i)
                if moves && tick * 2 > hz { player = [12000, 0, 24000] }
                let visible = i != 6 && i != 9 && (!moves || 2 * tick <= hz)
                let heard = i == 6 || i == 7 ? 320 : 0
                if i == 9 && tick == hz / 5 { a.state.alerted = true }
                let wall = i == 0 && tick > hz / 2 && tick < hz
                let blocked = (i == 4 && tick > hz) || (i == 5 && tick < hz * 3)
                let heading = tick % 3 == 0 ? 4096 : [0, -840, 124, 517][i % 4]
                let bearing = EnemyBearing(player &- old, yaw: a.yaw)
                let aware = a.state.detects(bearing, noise: heard, wall: !visible)
                var cue: CombatCue?, signal: CreeperControl.Signal?
                var id = 0
                switch a.state.mode {
                case .idle:
                    cue = a.state.idle(aware: aware, delta: dt, random: &r, pending: &pending, signal: &signal)
                case .walk:
                    a.state.walk(
                        from: [old.x, old.z], player: [player.x, player.z], bearing: bearing,
                        aware: aware, available: i != 8 && i != 10, delta: dt, random: &r,
                        blocked: { blocked }, wall: { _ in wall },
                        findHeading: { _, _ in heading == 4096 ? nil : heading })
                case .attack:
                    let hit = a.state.bite(
                        from: old, at: player, strikeHeight: a.hull.strikeHeight,
                        floor: 0, playerFloor: 0, blocked: blocked, delta: dt
                    ) { heading }
                    if let hit {
                        id = 53
                        if hit.audible {
                            cue = .bugBite
                        }
                    }
                default: break
                }
                a.state.alerted = false
                let offset = a.travel(delta: dt, gravity: (dt * 40141) >> 12)
                a.integrate(CombatMove(offset: offset, height: 0, material: 1))
                a.animate(delta: dt)
                let key = a.clock.motion.rawValue * 2 + (a.clock.active ? 1 : 0)
                let s = a.state
                var flags = s.hasAttacked ? 1 : 0
                if a.falling { flags += 4 }
                if s.home != nil { flags += 16 }
                if s.returning { flags += 32 }
                if s.paired { flags += 64 }
                let data = [
                    s.mode.rawValue, key, a.clock.time, s.speed, a.yaw, a.positionQ12.x, a.positionQ12.z,
                    s.limit, s.target.x, s.target.y, s.attackTimer, s.direction, s.chirpTimer, flags,
                    s.detected ? 1 : 0, (s.locked || i == 8) ? 1 : 0, cue?.rawValue ?? 0, id, Int(r.seed),
                ]
                for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            }
            #expect(check == checks[rate][i])
        }
    }
}

// Two original idle controls over 45 seconds. Prime an eligible call
// on the first update, then follow the unmodified random stream.
// At exactly 16 m a reply is scheduled, at (65536,64) it is not.
// An unanswered call outside the original time window remains pending.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperCalls() throws {
    let assets = try CreeperAssets(creeperDisc())
    let checks: [[UInt32]] = [
        [2765666314, 1764610562, 737624222, 3391799506, 1152066464],
        [1363488013, 1132826207, 3561409688, 1149565698, 678787968],
    ]
    for (rate, hz) in [25, 120].enumerated() {
        for i in 0..<5 {
            var r = CombatRandom()
            let points: [SIMD3<Int>] = [.zero, [i == 2 ? 65537 : 65536, 0, i == 3 ? 64 : 0]]
            var slots = points.indices.map { k in
                Creeper(
                    at: points[k], yaw: 0, difficulty: .normal, assets: assets,
                    step: i == 1 && k == 1 ? 12 : 3, random: &r
                ).state
            }
            var pending = 0
            if i == 4 {
                slots[0].waiting = true
                slots[0].chirpTimer = 10240
                pending = 1
            }
            if i != 4 {
                r = CombatRandom(seed: 3119446496)
                slots[i == 3 ? 1 : 0].chirpTimer = 16384
            }
            var check: UInt32 = 0
            for tick in 0..<(hz * 45) {
                let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
                for j in 0..<2 {
                    let k = i == 3 ? 1 - j : j
                    var signal: CreeperControl.Signal?
                    let cue = slots[k].idle(aware: false, delta: dt, random: &r, pending: &pending, signal: &signal)
                    if let signal {
                        slots[1 - k].listen(signal, offset: points[1 - k] &- points[k], pending: &pending)
                    }
                    let data = [
                        cue?.rawValue ?? 0, slots[0].chirpTimer, slots[1].chirpTimer,
                        slots[0].waiting ? 1 : 0, slots[1].waiting ? 1 : 0, pending, Int(r.seed),
                    ]
                    for v in data { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
                }
            }
            #expect(check == checks[rate][i])
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperPose() throws {
    // Separate COC.ANM read. 228 bytes per frame, 25 animated matrices,
    // unit scale. Accumulate parent transforms at Q8 precision.
    let model = try CreeperAssets(creeperDisc()).model
    let rows: [(Int, Int, SIMD3<Int>, Int, UInt32)] = [
        (94, 0, .zero, 0, 0xdae8fbf0),
        (118, 991, [320, 0, 1178], 2048, 0x1da05630),
        (10, 3102, [3151, -22, 62], -95, 0x0a9cbda0),
        (56, 899, [-707, -233, -115], -950, 0x81f14890),
        (83, 4022, [4096, 0, 1638], 730, 0xdefb32c0),
    ]
    for (key, t, p, yaw, expected) in rows {
        let sample = PoseSample(frame: key, next: key + 1, fraction: Float(t) / 4096)
        let pose = EnemyPose(model: model, sample: sample, position: p, yaw: yaw)
        var check: UInt32 = 0
        for i in 0..<26 {
            let v = pose.joint(i)
            for x in [v.x, v.y, v.z] { check = check &* 31 &+ UInt32(truncatingIfNeeded: x) }
        }
        #expect(check == expected, "COC key \(key)")
        let vertices = pose.positions(model: model)
        #expect(vertices.count == model.uvs.count)
        #expect(vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite })
    }
}

private func streetPair() throws -> World {
    let disc = try creeperDisc()
    let map = try disc.map(.opening, loadStory: false)
    var world = try World(map: map, combatAssets: CombatAssets(disc))
    world.reset(combatRules: CombatRules(opponents: .creepers))
    return world
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperFinish() throws {
    // EUR player_control.c 8744–8766. Use real boxes, measuring the
    // distance from Harry's origin to the horizontal box centre.
    var world = try streetPair()
    guard case .creeper(var bug) = world.combat?.enemies.first else {
        Issue.record("Lost COC")
        return
    }
    world.reset(combatRules: CombatRules(opponents: .ground))
    guard case .air(var bird) = world.combat?.enemies.first else {
        Issue.record("Lost BIRD")
        return
    }
    func select(_ slot: CombatActor, _ box: BodyVolume, _ range: Int, _ hold: Bool) -> FinishingMove? {
        let p = SIMD3(box.center.x, slot.position.y, box.center.z + Float(range) / 4096)
        return FinishingMove.select(
            from: p, yaw: 0, changingGait: false, aimedGun: false,
            held: hold, enemies: [slot]
        ) { _ in box }
    }
    #expect(select(.creeper(bug), bug.body, 2662, false) == nil)
    bug.down = true
    bird.control = .grounded
    for (actor, box, radius) in [(CombatActor.creeper(bug), bug.body, 2662), (.air(bird), bird.body, 4915)] {
        #expect(select(actor, box, radius, false)?.action == .kick)
        #expect(select(actor, box, radius, true)?.action == .stomp)
        #expect(select(actor, box, radius + 1, false) == nil)
    }
    bug.healthQ12 = 0
    #expect(select(.creeper(bug), bug.body, 2000, true) == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCreeperStreet() throws {
    var world = try streetPair()
    for arm in [Optional<Weapon>.none, .handgun, .shotgun, .rifle, .hammer] {
        var baseline: [[Int]]?
        for hz in [120, 30] {
            world.reset(combatRules: CombatRules(opponents: .creepers))
            try #require(world.combat?.status.enemies == 2)
            if let arm {
                world.combatKey(.select(arm), down: true)
                world.combatKey(.aim, down: true)
            }
            var trace: [[Int]] = [], cues: [Int] = [], attackers: Set<Int> = [], targets: Set<Int> = []
            var changes = 0, contacts = 0
            var lastHP = 100
            var alert = false, injury = false, spray = false, pool = false, knocked = false
            for tick in 0..<(hz * 10) {
                if arm != nil && tick == hz * 2 / 5 { world.combatKey(.attack, down: true) }
                if tick == hz * 8 {
                    world.combatKey(.attack, down: false)
                    world.combatKey(.aim, down: false)
                }
                world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
                guard let scene = world.combat, case .creeper(let a) = scene.enemies[0],
                    case .creeper(let b) = scene.enemies[1]
                else {
                    Issue.record("Lost COC pair")
                    return
                }
                if a.state.locked && b.state.locked {
                    Issue.record("Shared attack flag released too early")
                    return
                }
                if a.state.locked { attackers.insert(0) }
                if b.state.locked { attackers.insert(1) }
                if let target = scene.target { targets.insert(target) }
                alert = alert || (b.state.locked && a.state.alerted)
                injury = injury || scene.injury.footBank
                spray = spray || scene.effects.sprites.contains { !$0.smoke && $0.tile.palette == 6 }
                pool = pool || scene.effects.stains.contains { $0.tile.palette == 6 }
                knocked = knocked || a.down || b.down
                if scene.hp < lastHP {
                    changes += 1
                    lastHP = scene.hp
                }
                for sound in scene.sounds {
                    let id = sound.sample.id
                    cues.append(id)
                    if (1424...1427).contains(id) { #expect(sound.gain == 128) }
                    if id == 1424 { contacts += 1 }
                }
                if (tick + 1).isMultiple(of: hz / 30) {
                    var row = [scene.injury.health, scene.injury.pending, scene.target ?? -1, Int(scene.random.seed)]
                    for actor in [a, b] {
                        let p = actor.positionQ12
                        row += [
                            p.x, p.y, p.z, actor.yaw, actor.state.mode.rawValue, actor.clock.key, actor.clock.time,
                            actor.healthQ12, actor.state.attackTimer, actor.state.alerted ? 1 : 0,
                        ]
                    }
                    trace.append(row)
                }
            }
            if let baseline { #expect(trace == baseline) } else { baseline = trace }
            if let arm {
                #expect(!targets.isEmpty && knocked, "\(arm)")
                #expect(spray && pool && cues.contains(1425), "\(arm)")
                #expect(world.combat?.status.enemies == 0, "\(arm)")
            } else {
                #expect(attackers == [0, 1] && alert)
                #expect(contacts >= 2 && contacts == changes)
                #expect(injury && cues.contains(1329))
                #expect(world.combat?.status.enemies == 2)
            }
        }
    }
    world.reset(combatRules: CombatRules())
    #expect(world.combat?.hp == 100 && world.combat?.sounds.isEmpty == true)
    guard case .groaner = world.combat?.enemies.first else {
        Issue.record("Practice pair leaked")
        return
    }
}
