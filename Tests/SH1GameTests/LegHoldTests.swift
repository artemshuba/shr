import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// EUR player_control.c states 14, 15, 21 and 22 with Player_ReceiveDamage,
/// the protection timer and anim.c, compiled whole from ae9ba34 and driven
/// through ReceiveDamage, LogicUpdate and AnimUpdate with PAL MAP7_S02 rows
/// 0–9. Stubs: input, sound, vibration, bone matrices, a rounded sine and a
/// floored square root. The hurt sounds of attacks 43, 44, 46, 48 and 49 come
/// from the weapon table. The Stalker is scripted: where it stands, how it
/// turns, and drains that add damage while attackReceived is set. At 120 Hz
/// the fixed amounts per update (turn, input) apply on PAL polls. A path ends
/// once control returns, with death, or after 12 s.
///
/// TorsoHoldTests runs the same paths through states 10, 13, 16 and 20.
struct HoldReplay {
    /// Updates until the end and a checksum of 18 values on each of them.
    typealias Result = (ticks: Int, check: UInt32)

    static let cases = [
        Self(press: 4, drain: (20, 30, 49152), yaw: 130, captor: 2000, gap: 2170),
        Self(press: 4, drain: (20, 30, 49152), yaw: -90, captor: 64, gap: 1556, drift: 3),
        Self(difficulty: .easy, press: 2, drain: (13, 25, 41779), yaw: 2047, captor: 300, gap: 2170, drift: -5),
        Self(difficulty: .easy, press: 3, drain: (13, 25, 57016), yaw: -2048, captor: -1030, gap: 1556),
        Self(difficulty: .hard, press: 3, drain: (13, 25, 57016), yaw: 512, captor: -1535, gap: 2170, drift: 7),
        Self(difficulty: .hard, press: 2, drain: (13, 25, 52000), yaw: 1000, captor: 1999, gap: 1556),
        Self(drain: (13, 25, 52000), leaves: 60, captor: 1024, gap: 2170),
        Self(drain: (13, 25, 52000), captor: 1023, gap: 1556),
        Self(opening: 307200, drain: (20, 25, 52000), captor: 3071, gap: 2170),
        Self(difficulty: .hard, press: 5, opening: 212992, drain: (50, 23, 40960), yaw: 300, captor: 3372, gap: 1556),
        Self(press: 5, drain: (30, 30, 40960), hit: (18, 20480, 48), yaw: -700, captor: 1400, gap: 2170),
        Self(press: 3, hit: (45, 20480, 43), yaw: 77, captor: 177, gap: 1556),
        Self(captor: 2048, gap: 3279),
        Self(leaves: 60, captor: 2048, gap: 3276),
        Self(difficulty: .easy, press: 1, hit: (24, 409600, 43), yaw: 900, captor: -1100, gap: 2170),
        Self(press: 1, hit: (6, 409600, 43), yaw: -1500, captor: -700, gap: 1556),
        Self(press: 6, drain: (13, 1, 900), captor: 2100, gap: 2170, drift: 2),
        Self(drain: (13, 25, 52000), leaves: 70, captor: 100, gap: 1556),
        Self(press: 1, hit: (14, 0, 49), captor: 2048, gap: 2170),
        Self(difficulty: .hard, press: 1, hit: (46, 0, 49), gap: 1556),
        Self(difficulty: .easy, press: 1, hit: (34, 0, 49), captor: 2048, gap: 2170),
        Self(difficulty: .easy, press: 1, hit: (35, 4096, 49), captor: 2048, gap: 2170),
        Self(difficulty: .hard, press: 1, hit: (30, 409600, 43), gap: 1556),
    ]
    static let gridSize = 480

    var hold = PlayerPin.Hold.legs
    var difficulty = CombatDifficulty.normal
    var press = 0  // one press every so many polls, 0 for none
    var opening = 0  // damage that arrives with the grab
    var drain: (poll: Int, every: Int, damage: Int)?
    var leaves: Int?  // poll that moves the Stalker out of reach
    /// Attack 49 catches Harry again, with either hold.
    var hit: (poll: Int, damage: Int, attack: Int)?
    var yaw = 0, captor = 0
    var gap: Int  // distance to the Stalker
    var drift = 0  // its turn per poll

    /// One of the mixed holds. The same arithmetic picks them in C.
    static func grid(_ i: Int, hold: PlayerPin.Hold = .legs) -> Self {
        let damage = [41779, 57016, 30000, 0][i / 12 % 4]
        let regrab = i % 10 == 2
        let attack = [43, 44, 44, 46, 44, 48][i % 6]
        return Self(
            hold: hold, difficulty: [.easy, .normal, .hard][i % 3], press: [0, 1, 2, 5][i / 3 % 4],
            opening: i % 7 == 0 ? 20480 : 0, drain: damage == 0 ? nil : (12 + i % 5, 20 + i % 9, damage),
            leaves: i % 4 == 3 ? 20 + i % 60 : nil,
            hit: i % 5 == 2 ? (3 + i * 7 % 80, regrab ? 0 : 20480, regrab ? 49 : attack) : nil,
            yaw: (i * 1337 & 4095) - 2048, captor: (i * 2749 & 4095) - 2048,
            gap: 1400 + i * 37 % (hold == .legs ? 1900 : 2800),
            drift: i % 11 - 5)
    }

    func run(hz: Int) -> Result {
        var injury = PlayerInjury(difficulty: difficulty, location: .town)
        injury.contact(opening, from: 2)
        injury.grab(from: 2, hold)
        var placement = PlayerPin.Placement(point: [5000, -7000], yaw: yaw)
        var facing = captor
        var point =
            placement.point
            &- [(gap * CombatAngles.sine(facing)) >> 12, (gap * CombatAngles.sine(facing + 1024)) >> 12]
        var polls = 0, phase = 0
        var last: PlayerPin?
        var check: UInt32 = 0

        for tick in 0..<(hz * 12) {
            let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
            phase += 25
            let poll = phase >= hz
            if poll {
                phase -= hz
                polls += 1
                facing += drift
                if polls == leaves { point.x += 9000 }
                strike(&injury, poll: polls)
            }

            let step = CombatStep(delta: dt, control: poll ? polls * 4096 / 25 - (polls - 1) * 4096 / 25 : 0)
            let cue = injury.receive(heading: facing - placement.yaw, changingGait: false)
            _ = injury.advance(delta: dt)
            if let pin = injury.pin {
                let outcome = injury.struggle(
                    step, captor: PlayerPin.Captor(point: point, yaw: facing), placement: &placement,
                    pressed: press > 0 && polls % press == 0)
                #expect(!outcome.stopsCaptor && outcome.finished == (injury.pin == nil))
                last = injury.pin ?? pin
            }

            let row = outputs(injury, last: last, placement: placement, sound: cue ? injury.hurtSound.rawValue : 0)
            for v in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: v) }
            if injury.pin == nil { return (tick + 1, check) }
        }
        return (hz * 12, check)
    }

    private func strike(_ injury: inout PlayerInjury, poll: Int) {
        if let drain, injury.struck, poll >= drain.poll, (poll - drain.poll) % drain.every == 0 {
            injury.drain(drain.damage)
        }

        guard let hit, poll == hit.poll else { return }

        if hit.attack == 49 {
            injury.contact(hit.damage, from: 2)
            injury.grab(from: 2, hold)
        } else {
            let sound: CombatCue = hit.attack == 44 ? .beak : hit.attack == 46 ? .wound : .bite
            injury.contact(hit.damage, from: 2, sound: sound, attack: hit.attack)
        }
    }

    private func outputs(
        _ injury: PlayerInjury, last: PlayerPin?, placement: PlayerPin.Placement, sound: Int
    ) -> [Int] {
        let side = injury.pin?.side == .back ? 1 : 0
        let states: (held: [Int], released: [Int]) =
            hold == .legs ? ([14, 15], [21, 22]) : ([10, 13], [16, 20])
        let state =
            switch (injury.pin?.stage, injury.dead) {
            case (.held, _): states.held[side]
            case (.released, _): states.released[side]
            case (_, true): 8
            default: 0
            }
        // Death links from the pose of the hold and drops the inner cylinder.
        let playback = state == 8 ? injury.animation : last?.playback
        let body = injury.pin?.body ?? .standing
        let time = playback.map { $0.active ? $0.clip.keys.lowerBound * 4096 + $0.time : 0 }
        return [
            state, playback?.active == true ? 1 : 0, time ?? 0, playback?.active == true ? 0 : playback?.blend ?? 0,
            placement.yaw & 4095, placement.point.x, placement.point.y, injury.health, body.outer,
            state == 8 ? 0 : body.inner, body.offset.x, body.offset.y, last?.struggle ?? 0,
            0, injury.protection ?? -1, injury.struck ? 1 : 0, 777, sound,
        ]
    }
}

@Test func combatLegHold() throws {
    let expected: [Int: [HoldReplay.Result]] = [
        25: [
            (65, 0x4e12bc8e), (69, 0x4d9e82e4), (39, 0x5772933e), (44, 0x440e3ace), (68, 0xa3364c08),
            (59, 0xc29c3737), (89, 0xdf48f5e4), (188, 0x3fa0e928), (45, 0xc91d1b81), (73, 0x5db13713),
            (74, 0xa9e44af2), (59, 0x5b8a7a46), (29, 0x24d232f9), (89, 0x97d4be62), (34, 0x3f242de7),
            (6, 0x3e96eed7), (83, 0xf0eac999), (99, 0x3937010d), (38, 0x78c2fe51), (44, 0xd79ac50b),
            (34, 0x2fff6220), (34, 0x2fff6220), (30, 0x57a6e14b),
        ],
        120: [
            (303, 0xcfdc21ff), (322, 0xe526b9f4), (178, 0xb5dac96e), (202, 0xada54cdd), (318, 0x62250f4a),
            (274, 0xcc5c97c1), (418, 0xb7aec85b), (903, 0xe04bbb46), (216, 0x69a89482), (351, 0x9049bbae),
            (346, 0xdd982326), (274, 0xe68790c6), (130, 0x2b22cb15), (418, 0x10aca379), (154, 0x985f4f1c),
            (29, 0x6451606a), (390, 0x89fd1470), (466, 0x475ed8d2), (174, 0xa25b01aa), (202, 0x9e9a972e),
            (154, 0x9248bff5), (154, 0x9248bff5), (144, 0x04e89917),
        ],
    ]
    for hz in [25, 120] {
        let rows = try #require(expected[hz])
        #expect(rows.count == HoldReplay.cases.count)
        for (i, q) in HoldReplay.cases.enumerated() {
            let result = q.run(hz: hz)
            #expect(result == rows[i], "Hold \(i) at \(hz) Hz")
        }
    }
}

@Test(arguments: [(25, (47730, 0x28bd8e40)), (120, (225857, 0xc001daf3))])
func combatLegHoldGrid(hz: Int, expected: (updates: Int, check: UInt32)) {
    var updates = 0
    var check: UInt32 = 0
    for i in 0..<HoldReplay.gridSize {
        let result = HoldReplay.grid(i).run(hz: hz)
        updates += result.ticks
        check = check &* 31 &+ result.check
    }
    #expect(updates == expected.updates && check == expected.check)
}

@Test func combatLegHoldEntry() {
    // player_control.c 7216–7278 splits the sides at 90 and 270 degrees.
    func grabbed(_ heading: Int) -> PlayerPin? {
        var injury = PlayerInjury(location: .town)
        injury.grab(from: 0, .legs)
        #expect(injury.held && injury.struck && injury.pin == nil)
        let cue = injury.receive(heading: heading, changingGait: false)
        #expect(!cue && injury.health == 409600 && injury.bank == .legs)
        return injury.pin
    }
    #expect(grabbed(1023)?.side == .back && grabbed(1024)?.side == .front)
    #expect(grabbed(3071)?.side == .front && grabbed(3072)?.side == .back && grabbed(-1024)?.side == .back)
    #expect(grabbed(2048)?.stage == .held && grabbed(2048)?.hold == .legs)

    // Lines 1760–1810. Mashing thresholds in Q12 seconds of input.
    let limits = CombatDifficulty.allCases.map {
        [PlayerPin.threshold(.legs, .front, $0), PlayerPin.threshold(.legs, .back, $0)]
    }
    #expect(limits == [[700, 800], [1400, 1600], [2100, 2400]])

    // A walk-to-run link keeps the grab for the next update. A reaction to
    // another hit drops it, and that hit stays unanswered until the reaction ends.
    var injury = PlayerInjury(location: .town)
    injury.grab(from: 0, .legs)
    _ = injury.receive(heading: 2048, changingGait: true)
    #expect(injury.struck && injury.pin == nil)
    _ = injury.receive(heading: 2048, changingGait: false)
    #expect(injury.pin?.side == .front)
    var hurt = PlayerInjury(location: .town)
    hurt.contact(4096, from: 1)
    _ = hurt.receive(heading: 2048, changingGait: false)
    hurt.grab(from: 0, .legs)
    _ = hurt.receive(heading: 2048, changingGait: false)
    #expect(hurt.struck && !hurt.held && hurt.pin == nil && hurt.bank == .torso)
}

// Each hold has its own bank. A death blends from the pose of the hold, so
// it stays in that bank even after the hold is over.
@Test func combatHoldDeathBank() {
    func death(in hold: PlayerPin.Hold, updates: Int) -> PlayerInjury {
        var injury = PlayerInjury(location: .town)
        var placement = PlayerPin.Placement(point: .zero, yaw: 0)
        injury.grab(from: 0, hold)
        for _ in 0..<updates {
            _ = injury.receive(heading: 2048, changingGait: false)
            _ = injury.struggle(
                CombatStep(delta: 164, control: 164), captor: PlayerPin.Captor(point: .zero, yaw: 2048),
                placement: &placement, pressed: false)
        }
        injury.contact(500_000, from: 1)
        _ = injury.receive(heading: 2048, changingGait: false)
        return injury
    }
    let legs = death(in: .legs, updates: 10), ground = death(in: .ground, updates: 3)
    #expect(legs.dead && legs.pin == nil && legs.bank == .legs && legs.animation?.clip.keys == 678...713)
    #expect(ground.dead && ground.pin == nil && ground.bank == .pinned && ground.animation?.clip.keys == 678...713)
    #expect(!legs.struck && !ground.struck)
    // Within a link the weight goes on, 8 a second.
    #expect(legs.animation?.blend == 0 && death(in: .legs, updates: 2).animation?.blend == 2 * 164 * 8)
}

// PAL MAP7_S02 +0x1c1c0 rows 1 and 6–9, +0x1beb0 pairs 78 and 88–94 and
// independent checksums of the matching HB_M7S02 keys, 156 bytes each.
@Test(.needsDisc)
func combatLegHoldClips() throws {
    let disc = try TestDisc.library()
    let bank = try StalkerAssets(disc).harryBank
    let rows: [(ClosedRange<Int>, UInt32)] = [
        (678...713, 0xdc408bf7), (790...807, 0x54e71762), (808...825, 0x1fa09fba), (826...843, 0x190000f4),
        (844...861, 0x176587b5),
    ]
    for (keys, expected) in rows {
        let bytes = bank[((keys.lowerBound - 676) * 156)..<((keys.upperBound - 675) * 156)]
        #expect(bytes.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) } == expected)
    }

    let map = try disc.file("VIN/MAP7_S02.BIN")
    for offset in [
        0x38, 0x3c, 0x1c1c8, 0x1c1f0, 0x1c1f2, 0x1c1fc, 0x1c206, 0x1c20e, 0x1bf70, 0x1bf78, 0x1bf7e, 0x1bf84, 0x1bf88,
        0x1bfe8,
    ] {
        var mutated = map
        mutated[offset] ^= 1
        #expect(throws: FormatError.self) { try StalkerAssets.validateHold(mutated) }
    }
}

// Both sides of the hold together, from the catch to the escape or to
// Harry's death.
@Test(.needsDisc, arguments: [25, 120], [false, true])
func combatLegHoldStalker(hz: Int, back: Bool) throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    for escapes in [true, false] {
        var stalker = StalkerControl(yaw: 0, spawn: .hunting, assets: assets)
        stalker.state = .grab
        stalker.grabbing = true
        stalker.caught = true
        stalker.wait = 4096
        stalker.clock = StalkerClock(
            StalkerPlayback(
                starting: back ? .grabBehind : .grabFront, keys: 461...476, loops: false, key: 475, fraction: 0))
        var p = SIMD3<Int>.zero
        var placement = PlayerPin.Placement(point: [100, 2300], yaw: back ? 300 : 1900)
        var injury = PlayerInjury(location: .town)
        var random = CombatRandom()
        injury.grab(from: 0, .legs)

        var phase = 0, polls = 0, drains = 0
        var released: Int?, shaken: Int?
        for tick in 0..<(hz * 20) {
            let dt = ((tick + 1) * 4096) / hz - tick * 4096 / hz
            phase += 25
            let poll = phase >= hz
            if poll {
                phase -= hz
                polls += 1
            }
            let step = CombatStep(delta: dt, control: poll ? 164 : 0)

            _ = injury.receive(heading: stalker.yaw - placement.yaw, changingGait: false)
            _ = injury.advance(delta: dt)
            _ = injury.struggle(
                step, captor: PlayerPin.Captor(point: [p.x, p.z], yaw: stalker.yaw), placement: &placement,
                pressed: escapes && polls >= 70 && polls % 2 == 0)
            if injury.pin?.stage == .held && tick > hz {
                let turn = (placement.yaw - stalker.yaw - (back ? 0 : 2048)) & 4095
                #expect(injury.pin?.side == (back ? .back : .front) && min(turn, 4096 - turn) < 128)
            }
            if released == nil, injury.dead || injury.pin?.stage == .released { released = tick }

            if stalker.state == .grab {
                let harry = SIMD3(placement.point.x, 0, placement.point.y)
                let view = StalkerView(
                    point: harry, yaw: placement.yaw, lead: .zero, noise: 0, light: .day, alive: !injury.dead,
                    protected: injury.protection != nil, held: false, struck: injury.struck, step: step)
                let grip = stalker.hold(
                    view, from: p, reach: 0, eye: .zero, player: nil, collision: collision, assets: assets,
                    random: &random)
                if case .drained(let damage) = grip {
                    injury.drain(damage)
                    drains += 1
                }
                if stalker.state == .down { shaken = tick }
            }
            p = stalker.integrate(
                at: p, move: CombatMove(offset: stalker.travel(delta: dt, gravity: 0), height: 0, material: 1))
            stalker.clock.advance(delta: dt, speed: stalker.speed, assets: assets)
        }

        // Harry's update comes first. A broken hold still counts as an attack
        // on that update, his death does not.
        let end = try #require(released)
        #expect(shaken == (escapes ? end + 1 : end))
        #expect(injury.dead != escapes && injury.pin == nil && !injury.struck && drains > 1)
    }
}
