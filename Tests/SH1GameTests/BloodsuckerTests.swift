import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The three Bloodsuckers of the storeroom from their spawn on, with a Harry who walks as he is told. Times are Q12
/// seconds, distances native Q12 from the worms, and the first axis is the way that they face.
///
/// EUR bloodsucker.c with chara/combat.c 104–940 and 1172–1945, chara/anim.c, chara/utils.c and
/// Sfx_WithFalloffAndPitchPlay at ae9ba34, compiled for the host as MAP3_S03 with its animation rows and ROD.ANM. The
/// worms stand where the map puts them and start with steps 18, 19 and 20. The number of the case plus 1514 is the
/// seed. Every value that an update leaves goes into the checksum: animation, volume, damage, blood, levels, volumes of
/// both sounds and the state of the generator. Stubs: one wall that stops rays only, blood that is counted and not
/// drawn, sounds in the middle. Rounded sine and arctangent, floored square root.
///
/// The bite waits for the PAL poll, once per frame of the original. At 25 Hz this changes nothing.
struct BloodsuckerReplay {
    static let cases = [
        Self(player: [12288, 0]),
        Self(player: [14000, 0], walk: [-2000, 0], until: 20000, tenths: 120),
        Self(spawn: .fed, player: [14000, 0], walk: [-2000, 0], until: 20000, tenths: 120),
        Self(player: [10240, 0], tenths: 50),
        Self(player: [10239, 0], tenths: 50),
        Self(player: [10239, 0], walk: [1025, 0], until: 4096, tenths: 60),
        Self(player: [10239, 0], walk: [1026, 0], until: 4096, tenths: 60),
        Self(player: [9000, 500], walk: [400, 0], until: 40000, tenths: 200),
        Self(player: [12288, 0], bloodPack: 8192, tenths: 200),
        Self(player: [9000, 0], bloodPack: 1200, tenths: 200),
        Self(player: [7000, 900], bloodPack: 20000, tenths: 200),
        Self(spawn: .fed, player: [7000, 900], bloodPack: 20000),
        Self(player: [7000, 1600], wall: 300),
        Self(player: [7000, -1600], wall: -300),
        Self(player: [-3000, 1500]),
        Self(player: [7600, -400], walk: [0, 60], until: 60000, tenths: 200),
        Self(player: [10000, 900], walk: [20000, 0], until: 400, returns: true),
        Self(player: [10000, 900], walk: [9000, 0], until: 1700, returns: true),
    ]

    var spawn = BloodsuckerSpawn.hungry
    var player: SIMD2<Int>
    /// His way in a second, and when he stops.
    var walk = SIMD2<Int>.zero
    var until = 0
    /// Then he goes back the same way, and so on.
    var returns = false
    /// When the event of the blood pack changes their control.
    var bloodPack = Int.max
    /// A wall along the way that they face, to one side of them.
    var wall: Int?
    /// Length of the run in tenths of a second.
    var tenths = 100

    /// Sides, distances, paces and events in different rhythms.
    static func grid(_ n: Int) -> Self {
        let side = n * 911 % 7000 - 3500, drift = n % 3 * 700
        return Self(
            spawn: n % 4 == 3 ? .fed : .hungry, player: [2000 + n * 1337 % 14000, side],
            walk: [(n % 5 - 2) * 1500, side > 0 ? -drift : drift], until: 6000 + n % 7 * 5000,
            bloodPack: n % 6 == 5 ? 9000 + n * 40 : .max, wall: n % 11 == 4 ? (side > 0 ? 200 : -200) : nil)
    }

    func run(
        seed: Int, hz: Int, assets: BloodsuckerAssets, collision: TownCollision, tally: inout BloodsuckerTally
    ) {
        // The remainder of the native 61.2 m decides how the joints round. The rest of the place does not matter.
        let place = SIMD3(0, 0, 3)
        var worms = (0..<3).map { Bloodsucker($0, spawn: spawn, at: place, yaw: 1024, assets: assets) }
        var random = CombatRandom(seed: UInt32(seed)), phase = 0
        for tick in 0..<(hz * tenths / 10) {
            let now = tick * 4096 / hz, dt = (tick + 1) * 4096 / hz - now
            phase += 25
            let poll = phase >= hz
            if poll { phase -= hz }

            let time = returns ? until - abs(now % (2 * until) - until) : min(now, until)
            let harry = place &+ SIMD3(player.x + (walk.x * time) >> 12, 0, player.y + (walk.y * time) >> 12)
            let body = isHidden(harry, from: place) ? nil : BodyVolume.harry(CombatSpace.world(harry))
            for i in worms.indices {
                // The event writes control 4 between two updates, but never before the first one.
                if tick > 0 && now >= bloodPack { worms[i].drink() }
                worms[i].advance(player: harry, delta: dt)
                let hit = body.flatMap { poll ? worms[i].bite($0, collision: collision) : nil }
                let damage = hit == nil ? 0 : random.damageQ12(Bloodsucker.bite.damage)
                tally.add(worms[i], damage: damage, seed: random.seed)
                if i == 0 { tally.add(worms[i].sing(delta: dt), from: worms[i], player: CombatSpace.world(harry)) }
            }
        }
    }

    /// The ray ends at the near side of Harry's body.
    private func isHidden(_ harry: SIMD3<Int>, from p: SIMD3<Int>) -> Bool {
        guard let wall else { return false }

        let angle = CombatAngles.angle(harry.x - p.x, harry.z - p.z)
        let near = SIMD2(
            harry.x - p.x - (942 * CombatAngles.sine(angle)) >> 12,
            harry.z - p.z - (942 * CombatAngles.sine(angle + 1024)) >> 12)
        return WallProbe(walls: [(p.z + wall, -20000...40000)], from: [p.x, p.z], player: .zero).crosses(near)
    }
}

struct BloodsuckerTally {
    private(set) var check: UInt32 = 0
    private(set) var updates = 0
    private(set) var contacts = 0
    private(set) var acts: Set<BloodsuckerMotion> = []
    /// Attenuations of both sounds. -1 is silence.
    private var levels = [-1, -1]

    mutating func add(_ worm: Bloodsucker, damage: Int, seed: UInt32) {
        let control = worm.control, playback = control.playback, body = worm.body, outer = worm.cylinder
        let q = GroanerMovement.q, p = worm.positionQ12, hits = damage > 0 ? 1 : 0
        let offset = [q(body.center.x) - p.x, q(-body.center.z) - p.z]
        mix([
            control.state.rawValue, playback.motion.rawValue * 2 + (playback.active ? 1 : 0), playback.time,
            playback.alpha, playback.key, worm.healthQ12, outer.priority.rawValue, control.loudness,
            -q(outer.top), -q(outer.bottom), -q(body.bottom), -q(body.center.y), q(outer.radius), q(body.radius),
        ])
        mix(offset + offset + [damage, hits, hits * Bloodsucker.bite.bloodSize, Int(seed)])
        updates += 1
        contacts += hits
        acts.insert(playback.motion)
    }

    mutating func add(
        _ sounds: (hum: Int, gurgle: BloodsuckerVoice.Request?), from worm: Bloodsucker, player: SIMD3<Float>
    ) {
        func attenuation(_ volume: Int) -> Int {
            let camera = CameraPose(position: worm.position, yaw: 0, pitch: 0)
            return 255
                - CombatMix(loopAt: worm.position, volume: volume, range: 16, player: player, camera: camera).volume
        }

        levels[0] = attenuation(sounds.hum)
        switch sounds.gurgle {
        case .play(let volume): levels[1] = attenuation(volume)
        case .stop: levels[1] = -1
        case .keep, nil: break
        }
        mix([worm.voice.hum, worm.voice.gurgle, worm.voice.gurgles ? 3 : 1] + levels)
    }

    mutating func restart() -> UInt32 {
        defer { check = 0 }
        silence()
        return check
    }

    mutating func silence() {
        levels = [-1, -1]
    }

    private mutating func mix(_ values: [Int]) {
        for value in values { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }
    }
}

@Test(.needsDisc, arguments: [25, 120])
func combatBloodsucker(hz: Int) throws {
    let expected: [Int: [UInt32]] = [
        25: [
            0x24d224c1, 0x84cdea4a, 0xb7fede8b, 0x6bd8916e, 0x5c1c7289, 0x9bf743ef, 0x4d925975, 0x25e727cc,
            0x6e698c7c, 0xc8c51ddd, 0xe9535a6d, 0x4b4d470a, 0x379de451, 0x2c5529b1, 0xa6c4b3f6, 0xd484a856,
            0xa5936bca, 0xfef49211,
        ],
        120: [
            0xf4681997, 0x729886da, 0xfbef8756, 0x1a36ffe1, 0x82470a22, 0x89971fdf, 0x3a7d72a4, 0xd9237f75,
            0xb844bb3a, 0x84941690, 0xb9be0b32, 0x28231607, 0x1e5ef480, 0x97972180, 0xaff236c3, 0xdb3a104a,
            0x193b2ab3, 0x1e3893ef,
        ],
    ]
    let checks = try #require(expected[hz]), assets = try BloodsuckerAssets(TestDisc.library())
    let collision = try combatStreet()
    #expect(checks.count == BloodsuckerReplay.cases.count)

    var tally = BloodsuckerTally()
    for (i, q) in BloodsuckerReplay.cases.enumerated() {
        q.run(seed: 1514 + i, hz: hz, assets: assets, collision: collision, tally: &tally)
        #expect(tally.restart() == checks[i], "Path \(i)")
    }
    #expect(tally.acts.count == BloodsuckerMotion.allCases.count)
    #expect([tally.updates, tally.contacts] == [25: [16200, 468], 120: [77760, 463]][hz])
}

/// Sixty paths each, so that the parts run side by side.
@Test(.needsDisc, arguments: [25, 120], 0..<4)
func combatBloodsuckerGrid(hz: Int, part: Int) throws {
    let expected: [Int: [UInt32]] = [
        25: [0xa79fb804, 0x67fda7b0, 0x906adbf5, 0x208ff5e6],
        120: [0xcba0212a, 0x8b32abad, 0x9ac24585, 0x4dde5e3f],
    ]
    let assets = try BloodsuckerAssets(TestDisc.library()), collision = try combatStreet()
    var tally = BloodsuckerTally()
    for n in (part * 60)..<(part * 60 + 60) {
        BloodsuckerReplay.grid(n).run(seed: 1514 + n, hz: hz, assets: assets, collision: collision, tally: &tally)
        tally.silence()
    }
    #expect(tally.check == expected[hz]?[part])
}
