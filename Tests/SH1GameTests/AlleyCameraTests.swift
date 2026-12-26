import Foundation
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// Walks along the alley of MAP0_S00 against vcExecCamera itself, built from the reference for this Mac. All numbers
/// are the console's: Q12 metres with Y down, and 4096 units to a turn.
@Suite(.needsDisc)
struct AlleyCameraTests {
    private struct Walk {
        let start: SIMD2<Int>
        let yaw: Int
        /// Q12 metres per second, and the whole units of one step.
        let speed: Int
        let step: SIMD2<Int>
        var entrance: CameraDoor.Sway?
        /// Whether Harry runs after Cheryl, func_800DCA30.
        var isChase = false
        /// Whether the camera of the nightmare turns after him, no faster than its own limit.
        var isWaiting = false
        let checkpoints: [Checkpoint]
    }

    private struct Checkpoint {
        let step, road: Int
        let position, angles: SIMD3<Int>

        init(_ step: Int, road: Int, _ position: SIMD3<Int>, _ angles: SIMD3<Int>) {
            self.step = step
            self.road = road
            self.position = position
            self.angles = angles
        }

        var pose: CameraPose {
            let turn = SIMD3<Float>(angles) * .pi / 2048
            return CameraPose(position: scene(position), yaw: turn.y, pitch: -turn.x, roll: turn.z)
        }
    }

    /// One step of the PAL console, a 25th of a second.
    private static let elapsed: Float = 164 / 4096
    /// The console rounds every angle and distance.
    private static let distance: Float = 0.03, angle: Float = 0.02

    private let map: MapScene

    init() throws {
        map = try TestDisc.map(.opening)
    }

    /// The picture leans to its side and then almost over.
    @Test func stairs() {
        check(
            Walk(
                start: [-1_060_864, 933_888], yaw: 0, speed: 8192, step: [0, 328],
                checkpoints: [
                    Checkpoint(0, road: 69, [-1_060_352, -17146, 937_472], [-997, -509, 1400]),
                    Checkpoint(60, road: 69, [-1_060_352, -17146, 949_835], [-744, -46, 950]),
                    Checkpoint(200, road: 68, [-1_064_048, -18070, 990_106], [-595, 140, 667]),
                ]))
    }

    @Test func wheelchair() {
        check(
            Walk(
                start: [-1_064_960, 1_001_472], yaw: -1024, speed: 8192, step: [-328, 0],
                checkpoints: [
                    Checkpoint(0, road: 68, [-1_067_008, -18432, 1_002_496], [-944, -1323, -1298]),
                    Checkpoint(40, road: 67, [-1_074_365, -18432, 1_002_496], [-761, -1106, 1712]),
                    Checkpoint(100, road: 67, [-1_093_747, -18432, 1_002_496], [-754, -1106, 1589]),
                ]))
    }

    @Test func doorway() {
        check(
            Walk(
                start: [-1_032_192, 925_696], yaw: -683, speed: 4096, step: [-142, 82], entrance: .standard,
                checkpoints: [
                    Checkpoint(0, road: 70, [-1_027_581, -7987, 923_036], [-193, -684, 0]),
                    Checkpoint(40, road: 70, [-1_032_014, -7987, 925_577], [-265, -684, 0]),
                    Checkpoint(60, road: 70, [-1_032_061, -8107, 925_483], [-355, -667, 4]),
                    Checkpoint(90, road: 69, [-1_060_352, -10461, 937_472], [-402, 1153, 6]),
                ]))
    }

    /// From the road to the shots in front of Harry, which cut in and then follow him with their own inertia, and to
    /// the corner where Cheryl disappears.
    @Test func chase() {
        check(
            Walk(
                start: [-253_952, 499_712], yaw: 2009, speed: 20480, step: [49, -819], isChase: true,
                checkpoints: [
                    Checkpoint(0, road: 0, [-252_435, -8601, 509_839], [-189, -1983, 0]),
                    Checkpoint(5, road: 0, [-252_379, -8601, 508_853], [-177, -2005, 0]),
                    Checkpoint(6, road: 0, [-253_658, -8190, 503_004], [-119, 2048, 0]),
                    Checkpoint(20, road: 0, [-253_258, -8190, 496_243], [-105, 2043, 0]),
                    Checkpoint(200, road: 23, [-251_908, -8190, 348_822], [-102, 1899, 0]),
                    Checkpoint(376, road: 59, [-248_012, -2088, 195_092], [123, 1278, 0]),
                ]))
    }

    /// The camera of callback 15 waits behind the fence, and its turn stays behind Harry's walk.
    @Test func nightmare() {
        check(
            Walk(
                start: [-1_032_192, 912_000], yaw: 2048, speed: 5550, step: [9, -222], isWaiting: true,
                checkpoints: [
                    Checkpoint(0, road: 70, [-1_042_964, -3153, 899_317], [-27, 459, 0]),
                    Checkpoint(20, road: 71, [-1_042_964, -3153, 899_317], [-33, 563, 0]),
                    Checkpoint(60, road: 71, [-1_042_964, -3153, 899_317], [-40, 803, 0]),
                    Checkpoint(100, road: 71, [-1_042_964, -3153, 899_317], [-32, 1043, 0]),
                    Checkpoint(140, road: 71, [-1_042_964, -3153, 899_317], [-22, 1283, 0]),
                ]))
    }

    private func check(_ walk: Walk) {
        var camera = RoadCamera(zones: map.cameraZones, entrance: walk.entrance)
        let yaw = Float(walk.yaw) * .pi / 2048
        var chase = AlleyChaseCamera()
        var checkpoints = walk.checkpoints[...]
        for step in 0... {
            guard let next = checkpoints.first else { return }

            let point = walk.start &+ walk.step &* step
            if walk.isChase {
                let spot = scene([point.x, 0, point.y])
                camera.apply(chase.command(at: [spot.x, spot.z], yaw: yaw))
            } else if walk.isWaiting {
                camera.apply(
                    .slowShot(
                        eye: [-254.63, 0.77, -219.56], target: scene([point.x, 0, point.y]) + [0, 0.6, 0],
                        cuts: step == 0 ? .all : [], limits: NightmareScene.limits))
            }

            camera.update(
                CameraSubject(
                    position: scene([point.x, 0, point.y]), yaw: yaw, speed: Float(walk.speed) / 4096, turnRate: 0,
                    heading: yaw), seconds: Self.elapsed)
            guard step == next.step else { continue }

            checkpoints = checkpoints.dropFirst()
            #expect(camera.zoneID == next.road)
            #expect(simd_distance(camera.pose.position, next.pose.position) < Self.distance)
            let turn = (camera.pose.angles.rotation.inverse * next.pose.angles.rotation).angle
            #expect(min(turn, 2 * .pi - turn) < Self.angle, "Step \(step)")
        }
    }
}

/// From the console's Q12 metres.
private func scene(_ point: SIMD3<Int>) -> SIMD3<Float> {
    SIMD3<Float>(point) * SIMD3(1, -1, -1) / 4096
}
