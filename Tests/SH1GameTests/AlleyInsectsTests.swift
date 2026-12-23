import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The moths over the gurney and the insects at the dead end, func_800CC6E8 of MAP0_S00.
struct AlleyInsectsTests {
    private static let lamp = SIMD3<Float>(-258, 1.4, -244.1)
    private static let gurney = SIMD2<Float>(-257.4, -241.6)

    private func moths(_ insects: AlleyInsects) -> [SIMD3<Float>] {
        insects.shown.filter { $0.kind == .moth }.map(\.position)
    }

    private func crawlers(_ insects: AlleyInsects) -> [SIMD3<Float>] {
        insects.shown.filter { $0.kind == .crawler }.map(\.position)
    }

    private func advance(
        _ insects: inout AlleyInsects, pictures: Int, player: SIMD2<Float>, flame: SIMD3<Float>? = nil
    ) {
        for _ in 0..<pictures { insects.update(raw: 137, player: player, flame: flame) }
    }

    @Test func insectsLiveWhileHarryIsNear() {
        var insects = AlleyInsects()
        #expect(insects.shown.isEmpty)
        advance(&insects, pictures: 1, player: Self.gurney)
        #expect(moths(insects).count == 20 && crawlers(insects).count == 60)
        advance(&insects, pictures: 1, player: [-120, -240])
        #expect(insects.shown.isEmpty)
    }

    @Test func mothsStartAboveTheLamp() {
        var insects = AlleyInsects()
        insects.update(raw: 0, player: Self.gurney, flame: nil)
        for moth in moths(insects) {
            let way = moth - Self.lamp
            #expect(abs(way.x) <= 2.5 && abs(way.z) <= 2.5 && (-0.001...4).contains(way.y))
        }
    }

    @Test func mothsFlutterAroundTheLamp() {
        var insects = AlleyInsects()
        advance(&insects, pictures: 900, player: Self.gurney)
        var last = moths(insects), nearest = Float.infinity, sum: Float = 0
        for _ in 0..<900 {
            advance(&insects, pictures: 1, player: Self.gurney)
            let now = moths(insects)
            for (old, new) in zip(last, now) { #expect(simd_distance(old, new) < 0.12) }
            let distances = now.map { simd_distance($0, Self.lamp) }
            nearest = min(nearest, distances.min() ?? .infinity)
            sum += distances.reduce(0, +) / Float(distances.count) / 900
            last = now
        }
        #expect(nearest < 0.5 && sum < 8)
    }

    /// Half of them leave the lamp for the flame that Harry holds.
    @Test func mothsFollowTheLighter() {
        let flame = SIMD3<Float>(-257.4, 1.3, -232)
        func distance(_ flame: SIMD3<Float>?) -> Float {
            var insects = AlleyInsects(), sum: Float = 0
            for _ in 0..<1800 {
                advance(&insects, pictures: 1, player: Self.gurney, flame: flame)
                let last = moths(insects).suffix(5).map { simd_distance($0, [-257.4, 1.3, -232]) }
                sum += last.reduce(0, +) / 5 / 1800
            }
            return sum
        }
        #expect(distance(flame) < distance(nil) - 2)
    }

    @Test func crawlersFleeFromHarry() {
        var insects = AlleyInsects()
        let group = SIMD2<Float>(-250.5, -217.7)
        func close(_ insects: AlleyInsects) -> Int {
            crawlers(insects).count { simd_distance(SIMD2($0.x, $0.z), group) < 0.8 }
        }
        advance(&insects, pictures: 1, player: [-250.5, -224])
        #expect(close(insects) == 20 && crawlers(insects).allSatisfy { $0.y == 0 })

        advance(&insects, pictures: 120, player: group)
        #expect(close(insects) < 8)
    }

    @Test(.needsDisc) func insectsHaveFourPicturesEach() throws {
        let sprites = try #require(try TestDisc.library().map(.opening).opening).insectSprites
        #expect(sprites.width == 64 && sprites.height == 32 && sprites.rgba.count == 64 * 32 * 4)
        for kind in 0..<InsectSprites.kinds {
            for step in 0..<InsectSprites.steps {
                let drawn = (0..<256).count { index in
                    let x = step * 16 + index % 16, y = kind * 16 + index / 16
                    return sprites.rgba[(y * 64 + x) * 4 + 3] == 255
                }
                // Thin wings against a round body.
                #expect((kind == 0 ? 30...110 : 130...220).contains(drawn))
            }
        }
    }

    /// ``TownPlayer/lighterHand`` stands for the hand that the renderer poses.
    @Test(.needsDisc) func lighterHandMatchesTheModel() throws {
        let hero = try TestDisc.library().model("HERO"), rightHand = 10
        let collision = TownCollision(map: try TestDisc.library().map(.opening))
        var player = TownPlayer(collision: collision)
        #expect(player.lighterHand == nil)
        player.carryLighter()
        player.place(at: [-259, -238], facing: 0, collision: collision)
        let hand = try #require(player.lighterHand) - player.position
        for frame in stride(from: HeroStance.frames.lowerBound, to: HeroStance.frames.upperBound, by: 10) {
            let pose = hero.pose(sample: PoseSample(frame: frame), stabilizeIdle: true, raisesLighter: true)
            let joint = pose.joints[rightHand].columns.3
            #expect(simd_distance(SIMD3(joint.x, joint.y + HeroStance.originHeight, joint.z), hand) < 0.04)
        }
    }
}
