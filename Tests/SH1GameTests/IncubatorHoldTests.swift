import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Harry when the lightning of the Incubator hits him, or when it throws him back.
///
/// EUR player_control.c with Player_ReceiveDamage, state 7 and the reactions of the torso, the protection timer and
/// anim.c, compiled whole from ae9ba34 like the paths of LegHoldTests, with the PAL MAP7_S03 rows 0–6. The boss is
/// scripted. A path ends with death or after 180 PAL polls.
struct IncubatorHoldReplay {
    /// What hits him on a poll.
    struct Hit {
        enum Kind: Int { case shock, push, both }

        let poll: Int, kind: Kind, damage: Int, heading: Int

        init(_ poll: Int, _ kind: Kind, _ damage: Int = 1, heading: Int = 0) {
            self.poll = poll
            self.kind = kind
            self.damage = damage
            self.heading = heading
        }
    }

    /// Updates until the end and a checksum of 9 values on each of them.
    typealias Result = (ticks: Int, check: UInt32)

    static let cases = [
        Self(yaw: 300, hits: [Hit(3, .shock, 81920)]),
        Self(yaw: -700, hits: [Hit(3, .push, heading: 900)]),
        Self(
            difficulty: .hard, yaw: 1500,
            hits: [
                Hit(2, .push, heading: -1800), Hit(3, .push, heading: -1700), Hit(4, .push, heading: -1600),
                Hit(5, .shock, 40960), Hit(6, .push, heading: 5), Hit(40, .push, heading: 5),
            ]),
        Self(
            difficulty: .easy,
            hits: [
                Hit(2, .both, 81921, heading: 700), Hit(4, .shock, 40960), Hit(9, .push, heading: 2000),
                Hit(30, .both, 81921, heading: -1500),
            ]),
        Self(yaw: 2047, health: 20, hits: [Hit(2, .push), Hit(3, .shock, 81920)]),
        Self(yaw: 77, health: 40, hits: [Hit(2, .shock, 81920), Hit(3, .shock, 81920)]),
        Self(
            difficulty: .hard,
            hits: [
                Hit(2, .push), Hit(25, .push, heading: 512), Hit(50, .push, heading: 1536),
                Hit(75, .push, heading: 2560), Hit(100, .push, heading: 3584), Hit(125, .push, heading: 511),
            ]),
    ]
    static let gridSize = 240
    private static let polls = 180

    var difficulty = CombatDifficulty.normal
    var yaw = 0, health = 100
    var hits: [Hit]

    /// One of the mixed paths. The same arithmetic picks them in C.
    static func grid(_ i: Int) -> Self {
        var hits = [Hit]()
        for j in 0..<6 {
            let n = i * 7 + j * 5, kind = [Hit.Kind.shock, .push, .both][n % 3]
            let damage = kind == .shock ? 81920 >> (n % 4) : kind == .push ? 1 : 81920 >> (n % 3) + 1
            hits.append(
                Hit((hits.last?.poll ?? 0) + 1 + n * 3 % 23, kind, damage, heading: (n * 911 & 4095) - 2048))
        }
        return Self(
            difficulty: [.easy, .normal, .hard][i % 3], yaw: (i * 1337 & 4095) - 2048, health: 100 - i % 4 * 20,
            hits: hits)
    }

    func run(hz: Int) -> Result {
        var injury = PlayerInjury(difficulty: difficulty, location: .town, health: health * 4096)
        var check: UInt32 = 0, polls = 0, phase = 0, speed = 0, heading = 0, state = 0
        for tick in 0..<(hz * 24) {
            let delta = ((tick + 1) * 4096) / hz - tick * 4096 / hz
            phase += 25
            let isPoll = phase >= hz
            if isPoll {
                phase -= hz
                polls += 1
                for hit in hits where hit.poll == polls { strike(hit, &injury) }
            }

            let wasReacting = injury.reacting, attack = injury.pendingHeading == nil ? 7 : 0
            let way = injury.pendingHeading ?? 2048
            let cries = injury.receive(heading: way - yaw, changingGait: false)
            let starts = injury.reacting && !wasReacting
            if starts {
                state = attack == 7 ? 7 : Self.state(turn: way - yaw)
                speed = GroanerMovement.q(injury.momentum.speed(from: 0))
                heading = GroanerMovement.units(injury.momentum.heading(from: 0))
            }
            _ = injury.advance(delta: delta)
            speed = injury.momentum == .none ? 0 : max(0, speed - injury.momentum.drag(delta))

            // The reference has a frame on every update, at 120 Hz as well.
            let jolt = injury.takeJolt(isPoll: true), shove = Int(jolt.speed)
            let now = injury.dead ? 8 : injury.reacting ? state : 0
            let playback = injury.animation, isBusy = now != 0
            let pace = shove != 0 ? shove : speed
            let row = [
                now, isBusy && playback?.active == true ? 1 : 0, playback?.active == true ? playback?.time ?? 0 : 0,
                isBusy && playback?.active == false ? playback?.blend ?? 0 : 0, injury.health, isBusy ? pace : 0,
                isBusy && pace != 0 ? (shove != 0 ? -yaw : heading) & 4095 : 0, injury.protection ?? -1,
                cries ? injury.hurtSound.rawValue : 0,
            ]
            for value in row { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
            if injury.dead || polls >= Self.polls { return (tick + 1, check) }
        }
        return (hz * 24, check)
    }

    private func strike(_ hit: Hit, _ injury: inout PlayerInjury) {
        if hit.kind != .shock { injury.repel(from: 0, heading: hit.heading) }
        switch hit.kind {
        case .shock: injury.shock(hit.damage, from: 0)
        case .both: injury.shock(hit.damage - 1, from: 0)
        case .push: break
        }
    }

    /// PlayerState_DamageTorsoBack and the ones after it.
    private static func state(turn: Int) -> Int {
        switch turn & 4095 {
        case 512..<1536: 26
        case 1536..<2560: 24
        case 2560..<3584: 25
        default: 23
        }
    }
}

@Test(arguments: [25, 120])
func combatIncubatorHold(hz: Int) throws {
    let expected: [Int: [IncubatorHoldReplay.Result]] = [
        25: [
            (180, 0x9fdd_f36c), (180, 0xa19f_e3dc), (180, 0xae6c_8901), (180, 0x611f_6283), (3, 0xd5ad_4bed),
            (3, 0x155b_1ac6), (180, 0xc721_2c6d),
        ],
        120: [
            (864, 0xf1b2_9ce1), (864, 0x2739_b0fd), (864, 0xef62_b553), (864, 0x9337_a940), (15, 0x929a_fa95),
            (15, 0x24cd_58c5), (864, 0x59f0_5603),
        ],
    ]
    let rows = try #require(expected[hz])
    #expect(rows.count == IncubatorHoldReplay.cases.count)
    for (i, path) in IncubatorHoldReplay.cases.enumerated() {
        let result = path.run(hz: hz)
        #expect(result == rows[i], "Path \(i) at \(hz) Hz")
    }
}

@Test(arguments: [(25, (43200, 0x86f7_b121)), (120, (207_360, 0x3220_1e0d))])
func combatIncubatorHoldGrid(hz: Int, expected: (updates: Int, check: UInt32)) {
    var updates = 0
    var check: UInt32 = 0
    for i in 0..<IncubatorHoldReplay.gridSize {
        let result = IncubatorHoldReplay.grid(i).run(hz: hz)
        updates += result.ticks
        check = check &* 31 &+ result.check
    }
    #expect(updates == expected.updates && check == expected.check)
}

/// The Incubator throws back somebody whom her lightning still holds. He slides on from the shove of that blow, brakes
/// at full strength, and stops on the first frame without a push. Updates between two PAL frames make no difference.
@Test(arguments: [1, 5])
func repulseSlidesInLightning(updates: Int) {
    var injury = PlayerInjury(), speeds = [Int]()
    for frame in 0..<4 {
        if frame < 3 { injury.repel(from: 0, heading: -1239) }
        if frame == 0 { injury.shock(4096, from: 0) }
        _ = injury.receive(heading: 0, changingGait: false)
        for update in 0..<updates {
            _ = injury.advance(delta: 163 / updates, control: update == 0 ? 163 : 0)
            let jolt = injury.takeJolt(isPoll: update == 0)
            if update == 0 { speeds.append(Int(jolt.speed)) } else { #expect(jolt == .none) }
        }
    }
    #expect(speeds == [27793, 25339, 22885, 0])
}

/// A blow on the very frame after a reaction finds him in the last pose of it. The same reaction is over at once.
@Test(arguments: [1, 5])
func blowRightAfterReaction(updates: Int) {
    func blows(after rest: Int) -> (reacts: Bool, hurts: Bool) {
        var injury = PlayerInjury(location: .town)
        injury.shock(4096, from: 0)
        _ = injury.receive(heading: 0, changingGait: false)
        var frames = 0
        while injury.reacting || frames < rest {
            for update in 0..<updates {
                _ = injury.receive(heading: 0, changingGait: false)
                _ = injury.advance(delta: 163 / updates, control: update == 0 ? 163 : 0)
            }
            if !injury.reacting { frames += 1 }
        }
        let health = injury.health
        injury.shock(4096, from: 0)
        let cries = injury.receive(heading: 0, changingGait: false)
        return (injury.reacting, cries && injury.health == health - 4096)
    }

    #expect(blows(after: 1) == (false, true))
    #expect(blows(after: 2) == (true, true))
}
