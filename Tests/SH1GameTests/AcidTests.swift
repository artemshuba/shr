import SHCore
import Testing
@testable import SH1Game

/// Streams of acid against a wall, against Harry and into the dark. Native Q12.
///
/// EUR acid.c at ae9ba34, compiled for the host. A second stream follows the first after a second. The checksum takes
/// every picture of every update: its place, half of a side, brightness and which of the four it is. Then come the
/// attack on Harry and the state of the generator. The harness replaces the screen, the ray, the ground and the lamp by
/// formulas that this replay repeats, and its sine and arctangent are rounded.
struct AcidReplay {
    private enum Slot { case stream(AcidStream), spray(AcidSpray) }

    static let cases = [
        Self(from: [0, -6000, 0], to: [1000, -4000, 20000], eye: [0, -6000, -20000], harry: [1000, 20000]),
        Self(
            from: [3000, -2000, -8000], to: [-2000, -6000, 16000], eye: [0, -6000, -20000], wall: 14000,
            difficulty: .hard),
        Self(from: [0, -8000, 0], to: [4000, 0, 12000], eye: [0, -6000, -20000]),
        Self(from: [0, -4000, 0], to: [0, -5000, 9000], eye: [0, -6000, -20000]),
        Self(from: [-5000, -3000, 0], to: [-9000, -7000, 30000], eye: [0, -6000, -20000], dark: 24000),
        Self(from: [0, -6000, 0], to: [30000, -6000, 4000], eye: [0, -6000, -9050], difficulty: .hard),
        Self(
            from: [1500, -5000, 2000], to: [1200, -4000, 20000], eye: [0, -6000, -20000], harry: [1500, 15000],
            difficulty: .hard, hz: 120),
        Self(
            from: [0, -6000, 0], to: [1000, -3000, 20000], eye: [0, -6000, -20000], wall: 16000, dark: 15500, hz: 120),
    ]
    /// By the case: as the Twinfeeler spits, and with the speeds and the attack of MAP4_S05.
    static let expected: [AcidStream.Kind: [UInt32]] = [
        .twinfeeler: [
            0xcd44_4061, 0x8757_3a95, 0xa8da_a4c5, 0xd82f_16c8, 0x0e75_2f4e, 0x0a70_e932, 0xe2d7_e7b6, 0x0989_8a1e,
        ],
        .floatstinger: [
            0x6a89_5316, 0xd1e6_34e8, 0x79f9_d423, 0x5af5_a114, 0xdede_a640, 0x40d6_3644, 0x0fb8_145c, 0xfa52_b802,
        ],
    ]
    /// How long each case runs, seconds.
    private static let length = 8

    let from, to, eye: SIMD3<Int>
    /// A wall across Z.
    let wall: Int
    /// X and Z of a Harry two metres wide.
    let harry: SIMD2<Int>?
    /// There is no light from this Z on.
    let dark: Int
    let difficulty: CombatDifficulty
    let hz: Int

    private var slots = [Slot?](repeating: nil, count: 300)
    private var random = CombatRandom(seed: 0)
    private var check: UInt32 = 0, burns = 0

    private var camera: CameraView { CameraView(CameraPose(position: eye.rendered, yaw: 0, pitch: 0)) }

    init(
        from: SIMD3<Int>, to: SIMD3<Int>, eye: SIMD3<Int>, wall: Int = .max, harry: SIMD2<Int>? = nil,
        dark: Int = .max, difficulty: CombatDifficulty = .normal, hz: Int = 25
    ) {
        self.from = from
        self.to = to
        self.eye = eye
        self.wall = wall
        self.harry = harry
        self.dark = dark
        self.difficulty = difficulty
        self.hz = hz
    }

    mutating func run(_ kind: AcidStream.Kind, seed: Int) -> (check: UInt32, burns: Int) {
        random = CombatRandom(seed: UInt32(seed))
        for tick in 0..<(hz * Self.length) {
            if tick == 0 || tick == hz {
                add(.stream(AcidStream(kind, from: from, to: to, owner: 0, difficulty: difficulty)))
            }

            let delta = (tick + 1) * 4096 / hz - tick * 4096 / hz, before = burns
            for index in slots.indices {
                switch slots[index] {
                case .none: break
                case .stream(let stream): advance(stream, in: index, by: delta)
                case .spray(let drop): advance(drop, in: index, by: delta)
                }
            }
            mix(burns > before ? kind.rawValue : -1)
            mix(Int(random.seed))
        }
        return (check, burns)
    }

    private mutating func advance(_ incoming: AcidStream, in index: Int, by delta: Int) {
        var stream = incoming
        let event = stream.advance(delta, light: light, camera: camera, floor: { _ in 0 }, trace: trace)
        for drop in stream.drops {
            draw(drop.point, radius: drop.radius, brightness: drop.brightness, picture: drop.picture)
        }
        slots[index] = .stream(stream)
        switch event {
        case .none: break
        case .burns(let point):
            burns += 1
            splash(at: point, isOnHarry: true)
            splash(at: stream.position, isOnHarry: true)
        case .splashes: splash(at: stream.position, isOnHarry: false)
        case .ends: slots[index] = nil
        }
    }

    private mutating func advance(_ incoming: AcidSpray, in index: Int, by delta: Int) {
        var drop = incoming
        guard drop.advance(delta) else {
            slots[index] = nil
            return
        }

        slots[index] = .spray(drop)
        guard sees(drop.native) else { return }

        draw(
            drop.point, radius: drop.radius, brightness: drop.brightness(light: light(at: drop.native)),
            picture: drop.picture)
    }

    private mutating func splash(at point: SIMD3<Int>, isOnHarry: Bool) {
        for _ in 0..<AcidSpray.count { add(.spray(AcidSpray(at: point, isOnHarry: isOnHarry, random: &random))) }
    }

    private mutating func add(_ slot: Slot) {
        guard let free = slots.firstIndex(where: { if case .none = $0 { true } else { false } }) else { return }

        slots[free] = slot
    }

    private mutating func draw(_ point: SIMD3<Float>, radius: Float, brightness: Int, picture: Int) {
        let place = SIMD3<Int>(point * [4096, -4096, -4096], rounding: .toNearestOrAwayFromZero) &>> 4
        for value in [place.x, place.y, place.z, Int((radius * 4096).rounded()), brightness, picture] { mix(value) }
    }

    private mutating func mix(_ value: Int) { check = check &* 31 &+ UInt32(truncatingIfNeeded: value) }

    private func sees(_ point: SIMD3<Int>) -> Bool {
        let way = point &- eye
        return way.z > 0 && abs(way.x * 240) <= 200 * way.z && abs(way.y * 240) <= 160 * way.z
    }

    private func light(at point: SIMD3<Int>) -> Int { point.z >= dark ? 0 : 64 + ((point.x >> 7) & 127) }

    private func trace(from point: SIMD3<Int>, along way: SIMD3<Int>) -> AcidStream.Obstacle? {
        let near = min(point.z, point.z + way.z), far = max(point.z, point.z + way.z)
        if let harry, (near...far).contains(harry.y), abs(point.x - harry.x) < 4096, point.y > -6553 {
            return .harry(SIMD3(point.x, point.y, harry.y).rendered)
        }
        return far >= wall ? .other : nil
    }
}

@Test(arguments: AcidReplay.cases.indices, [AcidStream.Kind.twinfeeler, .floatstinger])
func acidStreams(_ n: Int, kind: AcidStream.Kind) {
    var replay = AcidReplay.cases[n]
    let (check, burns) = replay.run(kind, seed: 1514 + n)
    #expect(check == AcidReplay.expected[kind]?[n])
    #expect(burns == (replay.harry == nil ? 0 : 2))
}
