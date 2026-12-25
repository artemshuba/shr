import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Harry in Cybil's hands, or thrown down by her shot.
///
/// EUR player_control.c states 32, 33, 36 and 45 to 50 with Player_ReceiveDamage, the protection timer and anim.c,
/// compiled whole from ae9ba34 like the paths of LegHoldTests, with the PAL MAP6_S04 rows 0–19. Cybil is scripted. At
/// 120 Hz the fixed amounts per update (turn, input) apply on PAL polls. A path ends once control returns, with death,
/// or after 24 s.
struct CybilHoldReplay {
    /// Updates until the end and a checksum of 20 values on each of them.
    typealias Result = (ticks: Int, check: UInt32)

    static let cases = [
        Self(hold: true, press: 1, drain: (1, 1, 655), yaw: 130, captor: 2000, gap: 2539),
        Self(hold: true, press: 1, drain: (1, 1, 655), yaw: -90, captor: 64, gap: 3276, drift: 3),
        Self(hold: true, difficulty: .easy, press: 2, drain: (1, 1, 655), yaw: 2047, captor: 300, gap: 2539, drift: -5),
        Self(hold: true, difficulty: .hard, press: 1, drain: (1, 1, 655), yaw: -2048, captor: -1030, gap: 3276),
        Self(hold: true, opening: 327_680, drain: (1, 1, 655), yaw: 512, captor: -1535, gap: 2539),
        Self(hold: true, press: 3, opening: 368_640, drain: (1, 1, 655), yaw: 1000, captor: 1999, gap: 3276),
        Self(hold: true, drain: (1, 1, 655), leaves: 60, captor: 1024, gap: 2539),
        Self(hold: true, drain: (1, 1, 655), hit: (30, 409_600, 64), captor: 1023, gap: 2539),
        Self(hold: true, drain: (1, 1, 655), hit: (30, 409_600, 66), yaw: 300, captor: 3071, gap: 2539),
        Self(press: 2, opening: 245_760, captor: 2048, gap: 20000),
        Self(press: 2, opening: 245_760, captor: 100, gap: 20000),
        Self(difficulty: .hard, press: 1, opening: 184_320, yaw: -700, captor: 1400, gap: 9000),
        Self(difficulty: .easy, press: 3, opening: 245_760, yaw: 1500, captor: 1024, gap: 9000),
        Self(opening: 245_760, hit: (60, 204_800, 64), captor: 2048, gap: 9000),
        Self(opening: 245_760, hit: (90, 61440, 64), gap: 9000),
        Self(press: 5, opening: 245_760, hit: (12, 204_800, 63), yaw: 77, captor: 177, gap: 9000),
        Self(press: 3, opening: 409_600, yaw: 77, captor: 2177, gap: 9000),
        Self(press: 1, opening: 245_760, hit: (70, 20480, 65), yaw: 77, captor: 2177, gap: 9000),
    ]
    static let gridSize = 480

    /// She has him by the neck, or has shot him.
    var hold = false
    var difficulty = CombatDifficulty.normal
    var press = 0  // one press every so many polls, 0 for none
    var opening = 0  // damage that arrives with the attack
    var drain: (poll: Int, every: Int, damage: Int)?
    var leaves: Int?  // poll that moves her out of reach
    var hit: (poll: Int, damage: Int, attack: Int)?
    var yaw = 0, captor = 0
    var gap: Int  // distance to her
    var drift = 0  // her turn per poll

    /// One of the mixed paths. The same arithmetic picks them in C.
    static func grid(_ i: Int) -> Self {
        let damage = [41779, 57016, 30000, 0][i / 12 % 4], attack = 43 + i % 6
        return Self(
            hold: i % 2 == 0, difficulty: [.easy, .normal, .hard][i % 3], press: [0, 1, 2, 5][i / 3 % 4],
            opening: i % 2 == 0 ? 0 : 245_760, drain: damage == 0 ? nil : (12 + i % 5, 20 + i % 9, damage),
            leaves: i % 4 == 2 ? 20 + i % 60 : nil,
            hit: i % 5 == 2 ? (3 + i * 7 % 80, 20480, [45, 47].contains(attack) ? 44 : attack) : nil,
            yaw: (i * 1337 & 4095) - 2048, captor: (i * 2749 & 4095) - 2048, gap: 1400 + i * 37 % 2800,
            drift: i % 11 - 5)
    }

    func run(hz: Int) -> Result {
        var harry = CybilHoldHarry(self, hz: hz)
        var check: UInt32 = 0
        for tick in 0..<(hz * 24) {
            guard let row = harry.advance(tick) else { return (tick + 1, check) }

            for value in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
            if harry.isOver { return (tick + 1, check) }
        }
        return (hz * 24, check)
    }
}

/// The run of one path.
private struct CybilHoldHarry {
    /// player_control.c plays the same sounds for these attacks: g_Items_WeaponAttackInfos.
    private static let sounds: [Int: CombatCue] = [
        43: .bite, 44: .beak, 46: .wound, 48: .bite, 63: .burn, 64: .bite, 65: .wound, 66: .beak,
    ]

    private let path: CybilHoldReplay, hz: Int
    private var injury: PlayerInjury
    private var placement: PlayerPin.Placement
    private var facing: Int, point: SIMD2<Int>
    private var polls = 0, phase = 0
    /// What is left to read once he is free.
    private var last: PlayerPin?, lastThrow: PlayerThrow?, lastPlayback: CombatPlayback?
    private var speed = 0
    private(set) var isOver = false

    init(_ path: CybilHoldReplay, hz: Int) {
        self.path = path
        self.hz = hz
        injury = PlayerInjury(difficulty: path.difficulty, location: .town)
        placement = PlayerPin.Placement(point: [5000, -7000], yaw: path.yaw)
        facing = path.captor
        point =
            placement.point
            &- [(path.gap * CombatAngles.sine(facing)) >> 12, (path.gap * CombatAngles.sine(facing + 1024)) >> 12]
        if path.hold { injury.grab(from: 2, .neck) }
        contact(path.opening, attack: path.hold ? 66 : 63)
    }

    private mutating func contact(_ damage: Int, attack: Int) {
        injury.contact(damage, from: 2, sound: Self.sounds[attack] ?? .bite, attack: attack)
    }

    /// Nil once the game is over.
    mutating func advance(_ tick: Int) -> [Int]? {
        let delta = ((tick + 1) * 4096) / hz - tick * 4096 / hz
        phase += 25
        let isPoll = phase >= hz
        if isPoll {
            phase -= hz
            polls += 1
            facing += path.drift
            if polls == path.leaves { point.x += 9000 }
            hurt()
        }

        let step = CombatStep(delta: delta, control: isPoll ? polls * 4096 / 25 - (polls - 1) * 4096 / 25 : 0)
        let cue = injury.receive(heading: facing - placement.yaw, changingGait: false)
        if tick == 0 && !path.hold { speed = 6144 }
        let isLate = injury.fallIsOver && state != 8
        let fall = injury.advance(delta: delta)
        let momentum = injury.momentum
        let pressed = path.press > 0 && polls % path.press == 0
        injury.tumble(step, pressed: pressed)
        if isLate { return nil }

        // The body does not go on, but what it had stays there: player.moveSpeed.
        if injury.thrown != nil { speed = momentum == .none ? 0 : max(0, speed - momentum.drag(delta)) }
        if injury.pin != nil {
            _ = injury.struggle(
                step, captor: PlayerPin.Captor(point: point, yaw: facing), placement: &placement, pressed: pressed)
        }
        last = injury.pin ?? last
        lastThrow = injury.thrown ?? lastThrow
        lastPlayback = injury.pin?.playback ?? injury.animation ?? lastPlayback
        let row = outputs(sound: fall?.rawValue ?? (cue ? injury.hurtSound.rawValue : 0))
        isOver = state == 0 || state == 8
        return row
    }

    private mutating func hurt() {
        if let drain = path.drain, injury.struck, polls >= drain.poll, (polls - drain.poll) % drain.every == 0 {
            injury.drain(drain.damage)
        }
        if let hit = path.hit, polls == hit.poll { contact(hit.damage, attack: hit.attack) }
    }

    /// PlayerState
    private var state: Int {
        if let pin = injury.pin {
            let isBack = pin.side == .back
            return pin.stage == .held ? (isBack ? 33 : 32) : (isBack ? 20 : 16)
        }
        if let thrown = injury.thrown {
            let first =
                switch thrown.stage {
                case .flies: 45
                case .lies: 47
                case .rises: 49
                }
            return first + (thrown.side == .back ? 1 : 0)
        }
        guard injury.dead else { return 0 }

        return injury.animation?.clip.keys.lowerBound == 934 ? 36 : 8
    }

    private func outputs(sound: Int) -> [Int] {
        let state = state, body = injury.thrown?.body ?? .standing, playback = lastPlayback
        let isActive = playback?.active == true
        let time = playback.map { $0.active ? $0.clip.keys.lowerBound * 4096 + $0.time : 0 } ?? 0
        return [
            state, isActive ? 1 : 0, time, isActive ? 0 : playback?.blend ?? 0, placement.yaw & 4095,
            placement.point.x, placement.point.y, injury.health, 1228, state == 8 ? 0 : body.inner, 0, 0,
            last?.struggle ?? lastThrow?.struggle ?? 0, injury.thrown?.fade ?? 0, injury.protection ?? -1,
            injury.struck ? 1 : 0, speed, body.top, body.middle, sound,
        ]
    }
}

@Test(arguments: [25, 120])
func combatCybilHold(hz: Int) throws {
    let expected: [Int: [CybilHoldReplay.Result]] = [
        25: [
            (60, 0x0334_9b25), (60, 0x8062_992f), (60, 0xd4e8_0c08), (88, 0x8a19_43ba),
            (324, 0xe81c_37d2), (261, 0x7504_0727), (61, 0x9107_d1bb), (30, 0x0d90_c4c7),
            (228, 0x0638_7b35), (122, 0xe3a0_3aa6), (122, 0xbb29_5a0d), (112, 0xc30b_f543),
            (112, 0x0992_5f97), (92, 0xf25b_2dc9), (600, 0xf86b_c170), (12, 0xecfc_28cb),
            (1, 0x9d6b_4aae), (103, 0xc9a1_0871),
        ],
        120: [
            (279, 0xbdfc_5f63), (279, 0x1a56_58f5), (279, 0x3b12_ccbc), (411, 0xf742_e452),
            (1554, 0x0394_b3cb), (1253, 0x4492_cb50), (289, 0x52ce_533f), (144, 0x0128_2c1b),
            (1093, 0x4e2b_d782), (565, 0x9bc7_0f39), (565, 0xddca_1d85), (523, 0xf2e2_20a6),
            (518, 0xf619_4f95), (438, 0x70f5_1ec3), (2880, 0xb749_5ca2), (58, 0xcaf5_9134),
            (1, 0x2572_99a4), (474, 0xd408_a92d),
        ],
    ]
    let rows = try #require(expected[hz])
    #expect(rows.count == CybilHoldReplay.cases.count)
    for (i, path) in CybilHoldReplay.cases.enumerated() {
        let result = path.run(hz: hz)
        #expect(result == rows[i], "Path \(i) at \(hz) Hz")
    }
}

@Test(arguments: [(25, (64900, 0x05c7_aa0a)), (120, (308_013, 0x8762_1da2))])
func combatCybilHoldGrid(hz: Int, expected: (updates: Int, check: UInt32)) {
    var updates = 0
    var check: UInt32 = 0
    for i in 0..<CybilHoldReplay.gridSize {
        let result = CybilHoldReplay.grid(i).run(hz: hz)
        updates += result.ticks
        check = check &* 31 &+ result.check
    }
    #expect(updates == expected.updates && check == expected.check)
}
