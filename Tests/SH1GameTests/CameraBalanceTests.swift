import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// Harry comes out of a room of MAP7_S02 and walks straight at the camera, which stands at the end of its road.
@Suite(.needsDisc)
struct CameraBalanceTests {
    /// Where Harry stands behind row 80, in metres, and how he looks at the camera.
    private static let door = SIMD2<Float>(60, 56.4), yaw = Float.pi
    /// Metres per second, from the running original.
    private static let pace: Float = 1.3975
    /// How far Harry walked in the running original and where the target of the camera was then, vcWork.cam_tgt_pos.
    private static let targets: [(walked: Float, x: Float)] = [(0.6108, 60.106), (0.7647, 60.1138)]
    /// The eye still rests after this way.
    private static let restingWay: Float = 0.9175, restingX: Float = 60.083

    /// The pull towards the ideal place outweighs the push from Harry until he is near, at any rate of the ticks.
    @Test(arguments: [Float(25), 50, 120]) func theEyeWaitsForHarry(rate: Float) throws {
        let map = try TestDisc.map(Location(MapName(7, 2)))
        var camera = RoadCamera(zones: map.cameraZones), walked: Float = 0

        func update(speed: Float) {
            let place = SIMD3(Self.door.x, 0, Self.door.y + walked)
            let subject = CameraSubject(position: place, yaw: Self.yaw, speed: speed, turnRate: 0, heading: Self.yaw)
            camera.update(subject, seconds: 1 / rate)
        }

        for _ in 0..<Int(rate) { update(speed: 0) }

        var targets = Self.targets[...]
        while walked < Self.restingWay {
            walked += Self.pace / rate
            update(speed: Self.pace)
            guard let next = targets.first, walked >= next.walked else { continue }

            #expect(abs(camera.target.x - next.x) < 0.006, "\(camera.target.x) after \(walked) m")
            targets.removeFirst()
        }

        #expect(targets.isEmpty)
        #expect(abs(camera.pose.position.x - Self.restingX) < 0.01)
    }
}
