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
}

@Test(.needsDisc, arguments: 0..<4) func incubatorFires(_ n: Int) throws {
    let assets = try TestDisc.combatAssets().monsterIncubator.fires
    var fires = FallingFires(assets), random = CombatRandom(seed: UInt32(1514 + n)), sum = Checksum(), most = 0
    for frame in 0..<700 {
        fires.advance(FinaleReplay.delta(frame, case: n), isFed: frame < 500, random: &random) {
            FinaleReplay.floor(at: $0, hasHoles: n % 2 == 1)
        }
        // The reference also takes the sounds of a frame before its pictures.
        for place in fires.sounds { sum.add(CombatCue.groundFire.id, place.x, place.y, place.z, 255) }
        for picture in fires.pictures {
            let place = picture.position, origin = picture.frame.origin
            sum.add(picture.rolls ? 1 : 0, place.x, place.y, place.z, origin.x, origin.y, picture.size, picture.light)
        }
        most = max(most, fires.living.count)
        sum.add(fires.living.count, Int(random.seed))
    }
    #expect(sum.value == FinaleReplay.fires[n] && most == FallingFires.count)
}

@Test(.needsDisc, arguments: 0..<4) func incubatorHalo(_ n: Int) throws {
    let assets = try TestDisc.combatAssets().monsterIncubator
    var halo = Halo(.fights, assets: assets, boss: .zero), sum = Checksum()
    for frame in 0..<500 {
        if frame == 60 + 20 * n { halo.change(to: .falls) }
        if frame == 200 - 30 * n { halo.change(to: .fades) }
        let boss = SIMD3(
            572_211 + (frame * 97 % 900) * 16, (-5000 + frame * 7 % 3000) & ~15, -405_913 + (frame * 53 % 700) * 16)
        halo.advance(FinaleReplay.delta(frame, case: n), assets: assets, boss: boss)
        for cone in halo.shown {
            let near = CombatSpace.native(cone.near), far = CombatSpace.native(cone.far)
            sum.add(near.x, near.y, near.z, far.x, far.y, far.z)
            sum.add(cone.radius, cone.brightness, cone.limit, cone.shrinks ? 1 : 0)
        }
    }
    #expect(sum.value == FinaleReplay.halos[n])
}
