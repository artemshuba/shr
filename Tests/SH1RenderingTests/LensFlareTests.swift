import Foundation
import SH1Assets
import SH1TestSupport
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

/// shLensFlareEffect_Draw, shLensFlareMakeEffectTargetRate and WorldEnvRender_LightScreenInfoGet's two halves at ae9ba34
/// (EUR), compiled from C for a 320 by 256 screen and a projection of 240. Assumed: correctly rounded sines and arc
/// tangents. The original keeps whole pixels and drops the fractions of the colors.
@Test func lensFlareMatchesPackets() throws {
    for item in flares {
        let view = try #require(
            LensFlare.View(lamp: item.lamp, beam: simd_normalize(item.beam), projection: 240))
        #expect(simd_reduce_max(simd_abs(view.screen - SIMD2(item.screen.x, item.screen.y))) < 1.1)
        #expect(abs(view.depth - item.screen.z) < 1)
        // For the full flare and for 2424/4096 of it.
        for (intensity, target) in zip([1, Float(2424) / 4096], item.target) {
            #expect(abs(view.target(intensity: intensity) * 4096 - target) < 25, "\(item.lamp)")
        }

        let flare = LensFlare(strength: Float(item.strength) / 4096)
        let sprites = flare.sprites(view, centerVisible: item.visible)
        #expect(sprites.count == item.sprites.count)
        for (sprite, row) in zip(sprites.reversed(), item.sprites) {
            #expect(sprite.picture.rawValue == Int(row[0]))
            let layer: LensFlare.Layer = row[1] == 1 ? .front : .lamp(behind: (row[1] - 100) / 32)
            #expect(sprite.layer == layer)
            let color = SIMD3(row[2], row[3], row[4])
            #expect(simd_reduce_max(simd_abs(sprite.color - color)) < 3, "\(sprite) \(row)")
            for (index, corner) in sprite.corners.enumerated() {
                let expected = SIMD2(row[5 + 2 * index], row[6 + 2 * index])
                #expect(simd_reduce_max(simd_abs(corner - expected)) < 3, "\(sprite) \(row)")
            }
        }
        #expect(sprites.first?.subtracts == (item.strength > 0))
    }
}

/// The strength covers half of the way in a PAL frame, at any display rate, and a cut puts it out.
@Test func lensFlareFollowsTheLamp() throws {
    let view = try #require(LensFlare.View(lamp: [0, 0, 3], beam: [0, 0, -1], projection: 240))
    let target = view.target(intensity: 1)
    for steps in [1, 5] {
        var flare = LensFlare(strength: 0)
        for _ in 0..<steps {
            flare.update(view, intensity: 1, centerVisible: true, cut: false, seconds: 0.04 / Float(steps))
        }
        #expect(abs(flare.strength - target / 2) < 0.001)
        flare.update(view, intensity: 1, centerVisible: false, cut: false, seconds: 0.04)
        #expect(abs(flare.strength - target / 4) < 0.001)
        flare.update(view, intensity: 1, centerVisible: true, cut: true, seconds: 0.04)
        #expect(flare.strength == 0)
    }

    // Closer than half the projection the original draws nothing.
    #expect(LensFlare.View(lamp: [0, 0, 0.46], beam: [0, 0, -1], projection: 240) == nil)
    #expect(LensFlare.View(lamp: [0, 0, 0.48], beam: [0, 0, -1], projection: 240) != nil)
}

/// Harry's own body covers the flashlight from behind, and a wall covers it from anywhere.
@Test(.needsDisc)
func lampOcclusionByBodiesAndWalls() throws {
    let disc = try TestDisc.library(), resources = try CombatAssets(disc)
    let map = try disc.map(.opening, loadStory: false)
    var world = World(map: map, combatAssets: resources)
    world.reset(combatRules: CombatRules())
    for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }

    let player = try #require(world.visiblePlayer)
    let pose = try #require(resources.hero.pose(sample: player.sample))
    let place = player.position + [0, HeroStance.originHeight, 0]
    let lamp = NightStreet.Lamp(pose: pose, at: place, yaw: player.yaw)
    let body = LampOcclusion.Body(skin: resources.hero.skin, pose: pose, position: place, yaw: player.yaw)
    let occlusion = LampOcclusion(street: map, origin: .zero)
    let ahead = simd_normalize(SIMD3(lamp.direction.x, 0, lamp.direction.z))

    // Plain values, since a failed expectation would describe the whole street.
    func hides(_ point: SIMD3<Float>, from offset: SIMD3<Float>, _ bodies: [LampOcclusion.Body]) -> Bool {
        occlusion.hides(point, from: point + offset, bodies: bodies)
    }
    let front = hides(lamp.position, from: ahead * 2, [body])
    let back = hides(lamp.position, from: ahead * -2, [body])
    let alone = hides(lamp.position, from: ahead * -2, [])
    #expect(!front && back && !alone)

    // The road between the eye and a point under it.
    let buried = hides(player.position - [0, 0.5, 0], from: [0, 2, 0], [])
    #expect(buried)
}

private struct FlareCase {
    /// To the right, down and away from the camera, in metres.
    let lamp, beam: SIMD3<Float>
    /// Q12.
    let strength: Int
    let visible: Bool
    /// In pixels, and the depth in 1/256 m.
    let screen: SIMD3<Float>
    let target: [Float]
    /// The picture, 1 for the front or 100 with the buckets behind the lamp, the color and four corners.
    let sprites: [[Float]]
}

private let flares = [
    FlareCase(
        lamp: [0.3, -0.2, 3], beam: [0, 0.2588, -0.9659], strength: 4096, visible: true,
        screen: [23, -15, 768], target: [6144, 3987],
        sprites: [
            [0, 1, 40, 40, 40, -7, -45, 53, -45, -7, 15, 53, 15],
            [0, 1, 16, 16, 16, 12, -26, 34, -26, 12, -4, 34, -4],
            [0, 1, 48, 48, 48, -24, -60, 72, -60, -24, 36, 72, 36],
            [2, 1, 49, 49, 49, 26, -17, -6, 42, -32, -49, -64, 9],
            [2, 1, 0, 0, 0, 26, -16, -13, 38, -27, -55, -66, -1],
            [2, 1, 27, 27, 27, 26, -14, -38, 5, 8, -77, -56, -59],
            [2, 1, 24, 24, 24, 25, -13, -41, -12, 24, -79, -42, -78],
            [2, 1, 52, 52, 52, 22, -12, -17, -65, 76, -51, 37, -104],
            [2, 1, 4, 4, 4, 21, -12, -8, -71, 81, -41, 52, -101],
            [2, 1, 6, 6, 6, 19, -13, 30, -79, 85, -3, 95, -68],
            [2, 1, 96, 96, 96, 19, -14, 44, -76, 80, 11, 105, -51],
            [2, 1, 61, 61, 61, 19, -14, 51, -73, 77, 18, 109, -40],
            [2, 1, 76, 76, 76, 19, -16, 76, -51, 53, 40, 110, 6],
            [2, 1, 10, 10, 10, 19, -17, 78, -46, 48, 43, 108, 14],
            [2, 1, 96, 96, 96, 19, -18, 85, -25, 26, 48, 93, 41],
            [2, 1, 81, 81, 81, 22, -19, 70, 27, -24, 28, 24, 74],
            [2, 1, 96, 96, 96, 25, -19, 41, 46, -40, -3, -24, 62],
            [2, 1, 96, 96, 96, 25, -19, 35, 47, -41, -8, -30, 57],
            [2, 1, 66, 66, 66, 25, -18, 26, 48, -41, -17, -40, 49],
            [1, 1, 32, 48, 32, -12, -19, 20, -19, -12, 13, 20, 13],
            [1, 1, 56, 38, 24, -35, -24, 21, -24, -35, 32, 21, 32],
            [0, 1, 64, 24, 94, 13, -25, 33, -25, 13, -5, 33, -5],
        ]),
    FlareCase(
        lamp: [-1, 0.4, 5], beam: [0.6, 0.2588, -0.757], strength: 1500, visible: true,
        screen: [-48, 19, 1280], target: [1651, 977],
        sprites: [
            [0, 1, 33, 33, 33, -71, -5, -21, -5, -71, 45, -21, 45],
            [0, 1, 16, 16, 16, -59, 8, -37, 8, -59, 30, -37, 30],
            [0, 1, 35, 35, 35, -80, -16, 0, -16, -80, 64, 0, 64],
            [2, 1, 0, 0, 0, -45, 17, -74, 77, -104, -12, -134, 47],
            [2, 1, 11, 11, 11, -45, 18, -81, 73, -100, -19, -137, 37],
            [2, 1, 16, 16, 16, -45, 20, -108, 42, -66, -43, -129, -21],
            [2, 1, 0, 0, 0, -45, 21, -112, 25, -50, -45, -116, -41],
            [2, 1, 6, 6, 6, -49, 22, -90, -29, 3, -19, -39, -71],
            [2, 1, 9, 9, 9, -50, 22, -81, -36, 9, -10, -23, -68],
            [2, 1, 35, 35, 35, -52, 21, -44, -45, 14, 28, 22, -38],
            [2, 1, 20, 20, 20, -52, 20, -30, -42, 11, 42, 33, -20],
            [2, 1, 0, 0, 0, -52, 20, -23, -40, 7, 49, 37, -11],
            [2, 1, 0, 0, 0, -52, 18, 3, -19, -15, 73, 40, 36],
            [2, 1, 17, 17, 17, -52, 17, 6, -15, -20, 76, 38, 44],
            [2, 1, 14, 14, 14, -52, 16, 14, 6, -42, 82, 24, 72],
            [2, 1, 35, 35, 35, -49, 15, 1, 58, -93, 65, -43, 108],
            [2, 1, 35, 35, 35, -47, 15, -27, 79, -110, 34, -91, 98],
            [2, 1, 21, 21, 21, -46, 15, -33, 80, -111, 29, -98, 94],
            [2, 1, 0, 0, 0, -46, 15, -41, 82, -112, 20, -108, 86],
            [1, 1, 11, 17, 11, -23, -10, 3, -10, -23, 16, 3, 16],
            [1, 1, 20, 13, 8, -9, -29, 37, -29, -9, 17, 37, 17],
            [0, 1, 23, 8, 34, -58, 9, -38, 9, -58, 29, -38, 29],
        ]),
    FlareCase(
        lamp: [0.1, 0.1, 1.2], beam: [-0.3, 0.2588, -0.918], strength: 600, visible: true,
        screen: [19, 19, 307], target: [6144, 6144],
        sprites: [
            [0, 1, 31, 31, 31, -6, -3, 40, -3, -6, 43, 40, 43],
            [0, 1, 16, 16, 16, 8, 8, 30, 8, 8, 30, 30, 30],
            [0, 1, 14, 14, 14, -23, -13, 51, -13, -23, 61, 51, 61],
            [2, 1, 0, 0, 0, 23, 19, -25, 65, -24, -29, -71, 18],
            [2, 1, 6, 6, 6, 22, 19, -30, 60, -18, -34, -71, 7],
            [2, 1, 13, 13, 13, 21, 21, -45, 21, 22, -45, -45, -45],
            [2, 1, 0, 0, 0, 20, 22, -44, 5, 38, -42, -26, -60],
            [2, 1, 2, 2, 2, 17, 22, -6, -40, 79, 0, 57, -63],
            [2, 1, 0, 0, 0, 16, 22, 5, -44, 82, 11, 70, -55],
            [2, 1, 5, 5, 5, 15, 20, 43, -40, 75, 48, 103, -12],
            [2, 1, 5, 5, 5, 15, 19, 56, -33, 67, 60, 108, 8],
            [2, 1, 0, 0, 0, 15, 18, 62, -28, 61, 66, 109, 19],
            [2, 1, 0, 0, 0, 15, 16, 79, -1, 32, 81, 96, 64],
            [2, 1, 2, 2, 2, 15, 16, 81, 5, 27, 82, 92, 70],
            [2, 1, 7, 7, 7, 16, 15, 82, 27, 5, 81, 70, 92],
            [2, 1, 14, 14, 14, 20, 15, 53, 72, -38, 48, -5, 105],
            [2, 1, 14, 14, 14, 21, 16, 19, 82, -45, 13, -47, 80],
            [2, 1, 14, 14, 14, 22, 16, 13, 82, -44, 8, -53, 74],
            [2, 1, 0, 0, 0, 22, 17, 5, 81, -42, -1, -60, 63],
            [1, 1, 4, 7, 4, -9, -9, 15, -9, -9, 15, 15, 15],
            [1, 1, 8, 5, 3, -28, -28, 16, -28, -28, 16, 16, 16],
            [0, 1, 9, 3, 13, 9, 9, 29, 9, 9, 29, 29, 29],
        ]),
    FlareCase(
        lamp: [0.5, 0, 4], beam: [0.96, 0.2588, -0.1], strength: 2000, visible: true,
        screen: [30, 0, 1024], target: [855, 506],
        sprites: [
            [0, 1, 34, 34, 34, 8, -25, 60, -25, 8, 27, 60, 27],
            [0, 1, 16, 16, 16, 19, -11, 41, -11, 19, 11, 41, 11],
            [0, 1, 46, 46, 46, 6, -37, 88, -37, 6, 45, 88, 45],
            [2, 1, 18, 18, 18, 33, 2, -32, 18, 17, -63, -48, -47],
            [2, 1, 3, 3, 3, 33, 2, -33, 10, 25, -64, -41, -56],
            [2, 1, 7, 7, 7, 30, 3, -26, -31, 65, -54, 8, -88],
            [2, 1, 35, 35, 35, 29, 3, -17, -44, 77, -43, 31, -90],
            [2, 1, 46, 46, 46, 26, 2, 39, -64, 91, 15, 104, -51],
            [2, 1, 22, 22, 22, 26, 1, 50, -61, 88, 25, 112, -37],
            [2, 1, 0, 0, 0, 26, -1, 81, -38, 63, 54, 118, 17],
            [2, 1, 46, 46, 46, 26, -2, 88, -26, 50, 60, 112, 36],
            [2, 1, 46, 46, 46, 26, -3, 91, -19, 42, 62, 107, 46],
            [2, 1, 46, 46, 46, 28, -4, 91, 14, 9, 60, 73, 78],
            [2, 1, 21, 21, 21, 28, -4, 90, 20, 4, 58, 66, 82],
            [2, 1, 46, 46, 46, 29, -4, 79, 39, -14, 46, 36, 89],
            [2, 1, 7, 7, 7, 32, -3, 31, 63, -34, -4, -35, 62],
            [2, 1, 9, 9, 9, 33, -1, -3, 54, -22, -38, -59, 18],
            [2, 1, 20, 20, 20, 33, -1, -7, 51, -19, -42, -60, 11],
            [2, 1, 18, 18, 18, 33, 0, -14, 46, -13, -48, -60, -2],
            [1, 1, 15, 23, 15, -8, -13, 18, -13, -8, 13, 18, 13],
            [1, 1, 27, 18, 11, -33, -24, 15, -24, -33, 24, 15, 24],
            [0, 1, 31, 11, 45, 20, -10, 40, -10, 20, 10, 40, 10],
        ]),
    FlareCase(
        lamp: [0, -0.3, 2], beam: [0.1, 0.2588, 0.9607], strength: 0, visible: false,
        screen: [0, -35, 512], target: [1473, 872],
        sprites: [
            [0, 107, 30, 30, 30, -22, -56, 22, -56, -22, -12, 22, -12],
            [0, 107, 16, 16, 16, -11, -46, 11, -46, -11, -24, 11, -24],
            [0, 1, 0, 0, 0, -35, -64, 37, -64, -35, 8, 37, 8],
        ]),
]
