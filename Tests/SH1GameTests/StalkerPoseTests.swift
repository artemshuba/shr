import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// CLD2's sixteen joints while Harry walks by. Times are Q12 seconds.
///
/// The host build of HitReplay at ae9ba34, with the end of
/// sharedFunc_800D6970 that turns joint 3 through MulMatrix. This is
/// translated from its GTE products, Math_RotMatrixZxyNegGte from libkmath.s,
/// both with a rounded host sine. The hash takes the twelve numbers of every
/// joint's world matrix after each update, then angle_114, the position and
/// the seed. Seed 1514 plus the number of the path. The cries and their draws
/// are part of the run. A turn counts whenever angle_114 is not zero.
private struct HeadReplay {
    static let paths = [
        // Past its left side and past its right side, then across, faster than the head.
        HitReplay(player: [1500, 0, 6000], tenths: 100, walk: [-700, -500], protected: true, blows: []),
        HitReplay(player: [-800, 0, 5000], facing: 0, tenths: 100, walk: [600, 1800], protected: true, blows: []),
        HitReplay(
            difficulty: .hard, spawn: .swiping, yaw: 300, player: [3000, 0, 3000], facing: 0, tenths: 100,
            walk: [-1500, 2500], protected: true, blows: []),
        // Into a swipe or a grab, where the head turns back.
        HitReplay(spawn: .swiping, speed: 2000, yaw: -300, player: [1200, 0, 5000], tenths: 100, blows: []),
        // Hit twice while it looks at him, then killed.
        HitReplay(
            speed: 2000, player: [900, 0, 7000], tenths: 150, walk: [-300, 200], protected: true,
            blows: [
                .init(at: 9000, .points(60), push: [0, 0, -900]), .init(at: 22000, .points(60)),
                .init(at: 36000, .points(2000)),
            ]),
        // In the dark it loses him when he goes silent and keeps the turn.
        HitReplay(
            speed: 2000, player: [900, 0, 6000], facing: 0, light: .dark, noise: 250, tenths: 100,
            walk: [-900, 3000], protected: true, hush: 8000, blows: []),
        HitReplay(speed: 2000, player: [700, 0, 5000], frees: 9000, tenths: 100, blows: []),
        HitReplay(
            difficulty: .easy, speed: 0, yaw: 1500, player: [-5000, 0, -2000], facing: 0, tenths: 100,
            walk: [900, 900], protected: true, blows: []),
    ]

    var check: UInt32 = 0
    var turned = 0, widest = 0

    mutating func note(_ actor: HitActor) {
        let stalker = actor.stalker
        for bone in Stalker.pose(stalker, at: actor.p, assets: actor.assets).bones {
            for (row, offset) in [(bone.x, bone.offset.x), (bone.y, bone.offset.y), (bone.z, bone.offset.z)] {
                for v in [row.x, row.y, row.z, offset] { add(v) }
            }
        }
        for v in [stalker.twist, actor.p.x, actor.p.z, Int(actor.random.seed)] { add(v) }

        if stalker.twist != 0 { turned += 1 }
        widest = max(widest, abs(stalker.twist))
    }

    private mutating func add(_ value: Int) {
        check = check &* 31 &+ UInt32(truncatingIfNeeded: value)
    }
}

@Test(.needsDisc)
func combatStalkerHead() throws {
    let assets = try StalkerAssets(TestDisc.library())
    let collision = try combatStreet()
    let expected: [Int: [(check: UInt32, turned: Int, widest: Int)]] = [
        25: [
            (0xfcf1b927, 85, 180), (0xbf9e510f, 41, 80), (0x03827aff, 79, 79), (0x63afb9f2, 13, 60),
            (0xededf241, 50, 120), (0x53f6bee8, 114, 28), (0x04e19486, 21, 86), (0xfc4099bd, 51, 180),
        ],
        120: [
            (0x015405f2, 410, 180), (0xb859b79e, 326, 168), (0xa5a53a81, 287, 163), (0x72f006d2, 52, 64),
            (0x521d52f9, 226, 108), (0x78d9a9b7, 744, 76), (0xacff2bab, 90, 116), (0x3a021c29, 229, 172),
        ],
    ]
    for hz in [25, 120] {
        let results = try #require(expected[hz])
        #expect(results.count == HeadReplay.paths.count)
        for (i, path) in HeadReplay.paths.enumerated() {
            var head = HeadReplay(), tally = HitTally()
            path.run(seed: 1514 + i, hz: hz, voiced: true, assets: assets, collision: collision, tally: &tally) {
                head.note($0)
            }
            #expect(head.check == results[i].check, "Path \(i) at \(hz) Hz")
            #expect(head.turned == results[i].turned && head.widest == results[i].widest, "Path \(i) at \(hz) Hz")
        }
    }
}

/// PAL CLD2.ILM. Every packet has bit 15 at +6, and object 5 makes way for object 6.
@Test(.needsDisc)
func combatStalkerModel() throws {
    let assets = try CombatAssets(TestDisc.library())
    let model = assets.stalker.model
    #expect(model.translucent)
    let others = [
        assets.hero, assets.dog, assets.airScreamer, assets.scratcher.model, assets.creeper.model,
        assets.romper.model,
    ]
    #expect(others.allSatisfy { !$0.translucent })
    #expect(model.triangles == 236)
}
