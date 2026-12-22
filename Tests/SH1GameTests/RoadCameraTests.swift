import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Suite(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
struct RoadCameraTests {
    private let map: MapScene

    init() throws {
        let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
        let disc = try Library(url: URL(fileURLWithPath: path))
        map = try disc.map(.opening)
    }

    @Test func intersectionAndCuts() {
        var roads = CameraRoads(map.cameraZones)
        let north = SIMD2<Float>(0,1), across = SIMD2<Float>(1,0)
        var cut = roads.select(at: [-6,-153], travel: north)
        #expect(cut)
        #expect(roads.current?.id == 26)
        // The intersecting road has a deeper trigger here. Continuing
        // straight holds the old shot, turning selects the crossing.
        cut = roads.select(at: [-6,-120], travel: north)
        #expect(!cut)
        #expect(roads.current?.id == 26)
        cut = roads.select(at: [-6,-120], travel: across)
        #expect(!cut)
        #expect(roads.current?.id == 0)
        #expect(roads.rail(for: [-6,-130], player: [-6,-120], zone: map.cameraZones[0])
            .constrain([-6,-130]) == [-6,-130])
        var cafe = CameraRoads(map.cameraZones)
        cut = cafe.select(at: [3,-270], travel: north)
        #expect(cut)
        #expect(cafe.current?.id == 74)
        cut = cafe.select(at: [3,-272], travel: north)
        #expect(cut)
        #expect(cafe.current?.id == 75)
        cut = cafe.select(at: [3,-271.6], travel: north)
        #expect(!cut)
        #expect(cafe.current?.id == 75)
        cut = cafe.select(at: [3,-271.3], travel: north)
        #expect(cut)
        #expect(cafe.current?.id == 74)
    }

    @Test func displayCadenceDoesNotSteerCamera() {
        func trace(hz: Int) -> [CameraPose] {
            var world = World(map: map)
            world.skipOpening()
            var poses = [CameraPose]()
            for input: Set<Control> in [[.forward], [.forward,.left], [.stepRight], [.farView], [], [.stepLeft,.stepRight]] {
                for _ in 0..<hz { world.advance(seconds: 1 / Double(hz), controls: input, running: true) }
                poses.append(world.camera)
            }
            return poses
        }
        let reference = trace(hz: 120)
        for rate in [30,60] {
            for (a,b) in zip(reference, trace(hz: rate)) {
                #expect(a.position == b.position && a.yaw == b.yaw && a.pitch == b.pitch)
            }
        }
        #expect(reference[3].pitch != reference[4].pitch)
    }

    /// Checkpoints from vc_main.c and vw_calc.c with the PAL road table,
    /// Q12 tick 164 and host trig/sqrt. These are solver inputs, independent
    /// of character animation, collision response and display cadence.
    @Test func referenceTrajectory() {
        func check(_ camera: RoadCamera, _ position: SIMD3<Float>, _ yaw: Float, _ pitch: Float) {
            #expect(camera.zoneID == 26)
            #expect(simd_distance(camera.pose.position, position) < 0.015)
            #expect(abs((camera.pose.yaw - yaw).wrapped) < 0.009)
            #expect(abs(camera.pose.pitch - pitch) < 0.005)
        }
        var walking = RoadCamera(zones: map.cameraZones)
        var turning = walking
        for i in 0..<160 {
            let start = SIMD3<Float>(-24864,0,-626512) / 4096
            let position = start + SIMD3<Float>(0,0,Float(230*i)/4096)
            let angle = Float(2048 + min(i,10)*205) * .pi / 2048
            walking.update(CameraSubject(position: position, yaw: .pi, speed: i == 0 ? 0 : 5740/4096,
                                         turnRate: 0, heading: .pi), seconds: 164/4096)
            turning.update(CameraSubject(position: start, yaw: angle, speed: 0,
                                         turnRate: (1...10).contains(i) ? 2.5 * .pi : 0, heading: angle),
                           seconds: 164/4096)
            switch i {
            case 0: check(walking, [-5.552734,2.499756,-155.402588], -2.982059, 0.375825)
            case 80: check(walking, [-5.552734,2.5,-151.303223], -3.003534, 0.308330)
            case 100: check(turning, [-5.080078,2.464111,-150.879639], -0.424913, 0.417243)
            case 159: check(walking, [-5.552734,2.5,-146.867188], -3.003534, 0.308330)
            default: break
            }
        }
    }
}
