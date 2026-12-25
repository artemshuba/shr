import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The fire of the scene after the fight in MAP7_S03 and the light around the boss, against the original.
///
/// EUR map7_s03_3.c at ae9ba34 with vwRetNewVelocityToTargetVal and the tables of MAP7_S03.BIN, compiled for the host.
/// The checksum of the fire takes in every picture in the order of the original, every sound, the number of flames and
/// the state of the generator on 700 frames, the last 200 of them without new fire. The one of the light takes in both
/// cones on 500 frames, which change from the fight to the fall and then to the end. Stubs: a floor of steps with holes,
/// or a level one, and a boss that jumps about. func_800DA4EC divides by zero as the R3000 does, which the machine code
/// lets it.
private enum FinaleReplay {
    static let fires: [UInt32] = [0x8a2f_2ecf, 0x5ae3_bdff, 0x2349_3b49, 0xfe11_dc2c]
    static let halos: [UInt32] = [0x13d3_6024, 0xb333_97ec, 0xb82a_3c25, 0x3284_a9c6]

    static let deaths: [UInt32] = [0x6319_83a1, 0xe888_007e, 0xf33f_7d3b, 0x279c_65ff]
    static let escapes: [UInt32] = [0xaefe_5b48, 0xa5e8_cc0e, 0x91a0_4631, 0xb5ab_9bba]
    static let lastHalos: [UInt32] = [0xc531_a6ef, 0x69c9_ae16, 0x4888_8b22, 0x8730_d579]

    /// The length of a frame in the rhythm of a case, Q12 seconds.
    static func delta(_ frame: Int, case n: Int) -> Int {
        switch n {
        case 0: frame % 25 == 24 ? 160 : 164
        case 1: 163 + frame % 3
        case 2: 90 + frame * 37 % 200
        default: 246
        }
    }

    static func floor(at point: SIMD2<Int>, hasHoles: Bool) -> Int {
        guard hasHoles else { return 0 }

        return ((point.x >> 12) + (point.y >> 12)) % 4 == 0 ? 32768 : ((point.x >> 10) & 3) * 100
    }
}

extension Checksum {
    fileprivate mutating func add(_ numbers: Int...) {
        for number in numbers { mix(number) }
    }

    fileprivate mutating func add(_ halo: Halo) {
        for cone in halo.shown {
            let near = CombatSpace.native(cone.near), far = CombatSpace.native(cone.far)
            add(near.x, near.y, near.z, far.x, far.y, far.z)
            add(cone.radius, cone.brightness, cone.limit, cone.shrinks ? 1 : 0)
        }
    }

    /// The reference also takes the sounds of a frame before its pictures.
    fileprivate mutating func add(_ fires: FallingFires) {
        for sound in fires.sounds {
            add(sound.cue.id, sound.place.x, sound.place.y, sound.place.z, sound.volume)
        }
        for star in fires.stars { add(star.place.x, star.place.y, star.place.z, star.angle) }
        for picture in fires.pictures {
            let place = picture.position, origin = picture.frame.origin
            add(picture.rolls ? 1 : 0, place.x, place.y, place.z, origin.x, origin.y, picture.size, picture.light)
        }
    }
}

@Test(.needsDisc, arguments: 0..<4) func incubatorFires(_ n: Int) throws {
    let assets = try TestDisc.combatAssets()
    var fires = FallingFires(assets.fires, embers: assets.embers), random = CombatRandom(seed: UInt32(1514 + n)),
        sum = Checksum(), most = 0
    for frame in 0..<700 {
        fires.advance(
            FinaleReplay.delta(frame, case: n),
            order: frame < 500 ? FallingFires.Order(scene: .incubatorDies, step: 6) : nil, random: &random,
            project: { _ in .zero }, floor: { FinaleReplay.floor(at: $0, hasHoles: n % 2 == 1) })
        sum.add(fires)
        most = max(most, fires.living.count)
        sum.add(fires.living.count, Int(random.seed))
    }
    #expect(sum.value == FinaleReplay.fires[n] && most == FallingFires.count)
}

@Test(.needsDisc, arguments: 0..<4) func incubatorHalo(_ n: Int) throws {
    let assets = try TestDisc.combatAssets().halo
    var halo = Halo(.fights, assets: assets, boss: .zero), sum = Checksum()
    for frame in 0..<500 {
        if frame == 60 + 20 * n { halo.change(to: .falls) }
        if frame == 200 - 30 * n { halo.change(to: .fades) }
        let boss = SIMD3(
            572_211 + (frame * 97 % 900) * 16, (-5000 + frame * 7 % 3000) & ~15, -405_913 + (frame * 53 % 700) * 16)
        halo.advance(FinaleReplay.delta(frame, case: n), assets: assets, boss: boss)
        sum.add(halo)
    }
    #expect(sum.value == FinaleReplay.halos[n])
}

/// The scenes after the fight with the Incubus: the fire of each step, the embers with their light on the screen, and the
/// star. The reference runs the ends of func_800E62CC and of func_800E86BC with func_800E9874, so that the draws come in
/// the order of the original. Stubs: a camera without perspective that sees every star.
private struct IncubusFires {
    let isEscape: Bool
    /// 0 to 3, which also sets the rhythm.
    let number: Int

    /// Where the embers burst, native Q12.
    private var middle: SIMD3<Int> { [81920 + number * 5000, -number * 300, -12288 - number * 7000] }
    private var steps: ClosedRange<Int> { isEscape ? 1...7 : 12...41 }

    /// The checksum of a run through all steps.
    func run(_ assets: CombatAssets) -> UInt32 {
        var fires = FallingFires(assets.fires, embers: assets.embers, around: middle)
        var random = CombatRandom(seed: UInt32(1514 + number)), sum = Checksum()
        for step in steps {
            for frame in 0..<(14 + (step * 11 + number * 5) % 23) {
                fires.advance(
                    FinaleReplay.delta(frame, case: number), order: order(step: step, frame: frame), random: &random,
                    project: { [($0.x - 9000) / 97, ($0.y + 300) / 61] },
                    floor: { FinaleReplay.floor(at: $0, hasHoles: number % 2 == 1) })
                sum.add(fires)
                for level in fires.embers?.grid.levels ?? [] { sum.add(Int(level)) }
                sum.add(fires.living.count, fires.embers?.livingCount ?? 0, fires.embers?.volume ?? 0)
                sum.add(Int(random.seed))
            }
        }
        return sum.value
    }

    /// What the scene asks for.
    private func order(step: Int, frame: Int) -> FallingFires.Order {
        guard !isEscape else {
            return .init(scene: .escape, step: step, burstMask: 0x70, holdsEmbers: step < 4)
        }

        var order = FallingFires.Order(scene: .incubusDies, step: step)
        // The timer passes 700 with step 26, and the embers wait for the next frame.
        if (step, frame) > (26, 0) { order.burstMask = (step, frame) > (34, 0) ? 0xf8 : 0x70 }
        if step >= 34 { order.emberVolume = 32 }
        if (30..<33).contains(step) { order.stars = [0] }
        if (33..<40).contains(step) { order.stars = [1, 1] }
        return order
    }
}

@Test(.needsDisc, arguments: 0..<4) func incubusDiesInFire(_ n: Int) throws {
    #expect(try IncubusFires(isEscape: false, number: n).run(TestDisc.combatAssets()) == FinaleReplay.deaths[n])
}

@Test(.needsDisc, arguments: 0..<4) func escapeThroughFire(_ n: Int) throws {
    #expect(try IncubusFires(isEscape: true, number: n).run(TestDisc.combatAssets()) == FinaleReplay.escapes[n])
}

/// The light from the blow that kills the Incubus to the one that goes out over the child.
@Test(.needsDisc, arguments: 0..<4) func incubusHalo(_ n: Int) throws {
    let assets = try TestDisc.combatAssets().halo
    var halo = Halo(.strikes, assets: assets, boss: .zero), sum = Checksum()
    for frame in 0..<900 {
        switch frame {
        case 20 + 5 * n: halo.change(to: .swells)
        case 200 + 20 * n: halo.change(to: .flickers)
        case 520: halo.change(to: .settles)
        case 760: halo.change(to: .parts)
        default: break
        }
        halo.advance(FinaleReplay.delta(frame, case: n), assets: assets, boss: .zero)
        sum.add(halo)
    }
    #expect(sum.value == FinaleReplay.lastHalos[n])
}
