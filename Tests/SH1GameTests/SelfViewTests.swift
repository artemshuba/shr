import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd

@testable import SH1Game

/// What the functions of vc_main.c, compiled at ae9ba34 with vwMatrixToAngleYXZ, make of a head and a view. Q12
/// metres from the eye and 4096 units a turn, on the axes of the original.
private struct Sample {
    static let all: [Self] = [
        .init(
            26, 67, [462, -176, -4], 0, true, eye: [414, -610], [-7644, 2713, 12720], 0, share: 4096,
            [3118, 7234, 12865], -2),
        .init(
            2, -1543, [-1119, -43, -47], 0, true, eye: [55, 734], [8531, -2128, 10210], 40, share: 4096,
            [-10175, -164, -8833], -24),
        .init(
            3, -129, [-58, 294, 45], 0, true, eye: [576, -460], [-14447, 3060, -779], 80, share: 4096,
            [-2568, -5025, 13669], 45),
        .init(
            12, -168, [-467, 397, -188], 0, true, eye: [602, -425], [2371, -4505, -4551], 0, share: 2036,
            [507, -4849, -198], -47),
        .init(
            13, -598, [-314, -303, -11], 0, true, eye: [736, 33], [8913, -3665, 3109], 40, share: 1433,
            [3298, -1053, 4154], 23),
        .init(
            17, -698, [-894, -396, 107], 0, true, eye: [722, 145], [-14542, 6188, -6228], 80, share: 4096,
            [-7577, 13661, 6678], 107),
        .init(
            17, 1560, [1449, 84, 125], 15487, true, eye: [-732, 90], [10867, 7323, -10509], 0, share: 3647,
            [10763, 5885, -11458], 0),
        .init(
            22, -1760, [-2139, 293, -127], 0, true, eye: [-188, 712], [-10307, 7450, 8326], 40, share: 3066,
            [-1110, 5871, -8456], -38),
        .init(
            27, -1656, [-1744, 115, -178], 0, true, eye: [-73, 733], [-8964, 5451, 1473], 80, share: 4096,
            [-5568, 3919, -8117], -89),
        .init(
            15, -1647, [-1626, 38, 40], 0, true, eye: [-63, 734], [11552, 4665, -804], 0, share: 1433,
            [5079, 4190, -3963], 6),
        .init(
            26, 378, [556, 277, -169], 0, true, eye: [87, -732], [-13224, -9273, 7680], 40, share: 4096,
            [9469, -9452, 11867], -85),
        .init(
            2, 1832, [1686, -13, -130], 0, true, eye: [-633, 378], [-6855, -8436, 2997], 80, share: 3798,
            [2894, -4702, -8789], -55),
        .init(
            3, -830, [-596, -121, 67], 13190, true, eye: [678, 288], [12293, -8032, -1122], 0, share: 2499,
            [-3628, -4053, 2559], 40),
        .init(
            12, -1172, [-856, -358, 86], 0, true, eye: [442, 589], [-7903, -1457, 13426], 40, share: 4096,
            [-12669, 8932, -2140], 43),
        .init(
            13, -1501, [-1260, 108, 140], 0, true, eye: [102, 729], [685, -504, -13703], 80, share: 1433,
            [-3261, -710, -11942], 76),
        .init(
            17, -271, [-645, 226, 57], 0, false, eye: [410, -613], [-14786, 1431, -8713], 0, share: 2242,
            [-10875, -906, 4360], 31),
        .init(
            17, 1746, [1398, -90, 148], 13187, false, eye: [-440, 591], [7060, -8700, -10862], 40, share: 2497,
            [6941, -5053, -12622], 15),
        .init(
            22, -926, [-1130, -25, -101], 0, false, eye: [736, 18], [-4023, 9003, -9970], 80, share: 4096,
            [-12224, 6573, -2006], -51),
        .init(
            27, 1403, [975, 284, -190], 0, false, eye: [-677, 291], [13319, 188, 458], 0, share: 4096,
            [11138, 144, -7319], -95),
        .init(
            15, -1507, [-1697, -139, -83], 0, false, eye: [448, 584], [656, -433, 11396], 40, share: 768,
            [-1047, -408, 7813], 24),
    ]

    let animation, yaw: Int
    /// Yaw, pitch and roll.
    let head: SIMD3<Int>
    /// How far away the enemy is, or 0 without one.
    let enemy: Int
    let hasOption: Bool
    /// From the head.
    let eye: SIMD2<Int>
    let view: SIMD3<Int>
    let roll, share: Int
    let turned: SIMD3<Int>
    let turnedRoll: Int

    init(
        _ animation: Int, _ yaw: Int, _ head: SIMD3<Int>, _ enemy: Int, _ hasOption: Bool, eye: SIMD2<Int>,
        _ view: SIMD3<Int>, _ roll: Int, share: Int, _ turned: SIMD3<Int>, _ turnedRoll: Int
    ) {
        (self.animation, self.yaw, self.head, self.enemy, self.hasOption) = (animation, yaw, head, enemy, hasOption)
        (self.eye, self.view, self.roll, self.share) = (eye, view, roll, share)
        (self.turned, self.turnedRoll) = (turned, turnedRoll)
    }
}

struct SelfViewTests {
    private static let unit = Float.pi / 2048
    private static let native = SIMD3<Float>(1, -1, -1)
    /// HarryAnim_FallForward and HarryAnim_FallBackward.
    private static let falls = [22, 23]

    @Test func headTurnsTheViewAsInTheOriginal() {
        for (index, sample) in Sample.all.enumerated() {
            let yaw = Float(sample.yaw) * Self.unit
            var subject = CameraSubject(position: .zero, yaw: yaw, speed: 0, turnRate: 0, heading: yaw)
            if sample.enemy > 0 {
                subject.enemy = CameraEnemy(slot: 0, distance: sample.enemy, height: 0, lift: 0)
            }

            // The columns of Y, X and Z turns on axes with Y down, where a positive pitch looks up.
            let angles = SIMD3<Float>(sample.head) * Self.unit
            let turn =
                simd_quatf(angle: angles.x, axis: [0, 1, 0]) * simd_quatf(angle: angles.y, axis: [1, 0, 0])
                * simd_quatf(angle: angles.z, axis: [0, 0, 1])
            let isFall = Self.falls.contains(sample.animation)
            var head = HeadView(
                BonePlace(axes: simd_float3x3(turn), position: .zero),
                motion: isFall ? nil : PlayerLocomotion.Motion(rawValue: sample.animation))
            head.falls = isFall

            let eye = SelfView.eye(for: subject, head: head, isFirst: false, hasOption: sample.hasOption)
            let offset = (eye - head.position) * Self.native * 4096
            #expect(simd_distance([offset.x, offset.z], SIMD2<Float>(sample.eye)) < 4, "\(index)")

            var way = SIMD3<Float>(sample.view) / 4096 * Self.native, roll = Float(sample.roll) * Self.unit
            SelfView.turn(&way, roll: &roll, with: head, of: subject, share: Float(sample.share) / 4096)
            #expect(simd_distance(way * Self.native * 4096, SIMD3<Float>(sample.turned)) < 60, "\(index)")
            #expect(abs(roll / Self.unit - Float(sample.turnedRoll)) < 2, "\(index)")
        }
    }

    /// vcRetSelfViewEffectRate at the edges of its distances.
    @Test func shareFallsWithDistanceAndEnemies() {
        let place = BonePlace(axes: matrix_identity_float3x3, position: .zero), head = HeadView(place, motion: .idle)
        func share(_ distance: Float, enemy: Float? = nil, isDoor: Bool = false) -> Float {
            let enemy = enemy.map { CameraEnemy(slot: 0, distance: Int($0 * 4096), height: 0, lift: 0) }
            return SelfView.share(of: head, from: head.position + [distance, 0, 0], enemy: enemy, isDoor: isDoor)
        }

        #expect(share(0.4) == 1 && share(1.3) == 0 && abs(share(0.85) - 0.5) < 0.001)
        #expect(share(0, isDoor: true) == 0.35)
        #expect(share(0, enemy: 1.9) == 0 && abs(share(0, enemy: 3) - 0.5) < 0.001 && share(0, enemy: 5) == 1)
    }

    @Test func shakingStaysSmall() {
        let view = ViewAngles(yaw: 1, pitch: 0.2), limit = 5 * Self.unit
        for step in 0..<200 {
            let shaken = SelfView.shaking(view, at: Double(step) / 10)
            #expect(abs(shaken.yaw - view.yaw) < limit && abs(shaken.pitch - view.pitch) < limit)
            #expect(abs(shaken.roll) < limit * 2)
        }
        #expect(SelfView.shaking(view, at: 1) != SelfView.shaking(view, at: 2))
    }

    /// The option of the finished game puts the view button on Harry's eyes, and letting go gives the usual view back.
    @Test(.needsDisc) func optionLooksThroughHarry() throws {
        var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
        world.finishForExploration()
        world.options.usesSelfView = true
        func isAtHead() -> Bool {
            let head = world.player.position + [0, 1.6, 0]
            return simd_distance(world.camera.position, head) < 0.4
        }

        for _ in 0..<60 { world.advance(seconds: 1 / 120, controls: [], running: false) }
        #expect(!world.roadCamera.isSelfView && !isAtHead())
        for _ in 0..<60 { world.advance(seconds: 1 / 120, controls: [.farView], running: false) }
        let turn = (world.camera.yaw - world.player.yaw).wrapped
        #expect(world.roadCamera.isSelfView && isAtHead() && abs(turn) < 0.6)
        for _ in 0..<2 { world.advance(seconds: 1 / 120, controls: [], running: false) }
        #expect(!world.roadCamera.isSelfView)
    }

    /// Two pieces of the towns never show it, and neither do they look ahead with the option on.
    @Test(.needsDisc) func townsForbidItInTwoPlaces() throws {
        let areas = try [Location.town, .opening].map { try #require(try TestDisc.map($0).area?.noSelfView) }
        #expect(areas.allSatisfy { all($0.low .< $0.high) && $0.low.x == 201.8 })
        #expect(try TestDisc.map(.cafe).area?.tag == "THR")
        #expect(try TestDisc.map(.nowhere).area?.noSelfView == nil)
    }

    /// Road 64 of the last maps has the view of its own, whatever the options say.
    @Test(.needsDisc) func lastMapsHaveARoadWithIt() throws {
        let zones = try TestDisc.map(.nowhere, loadStory: false).cameraZones
        let road = try #require(zones.first { if case .shoulder = $0.view { true } else { false } })
        let middle = (road.trigger.low + road.trigger.high) / 2
        var subject = CameraSubject(
            position: [middle.x, 0, middle.y], yaw: 1, speed: 0, turnRate: 0, heading: 1)
        subject.head = HeadView(above: subject)
        var camera = RoadCamera(zones: zones)
        #expect(camera.followsHead(farView: false, mode: .ahead))

        for _ in 0..<120 { camera.update(subject, seconds: 1 / 120) }
        #expect(camera.zoneID == road.id && camera.isSelfView)
        #expect(simd_distance(camera.pose.position, [middle.x, 1.8, middle.y]) < 0.25)
        #expect(abs((camera.pose.yaw - 1).wrapped) < 0.05)
    }
}
