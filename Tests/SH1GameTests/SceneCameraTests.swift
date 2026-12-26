import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// What a scene may tell the camera of the roads.
@Suite(.needsDisc)
struct SceneCameraTests {
    private static let step: Float = 1.0 / 60
    private static let place = SIMD3<Float>(3, 0, -270)
    private static let subject = CameraSubject(position: place, yaw: 0, speed: 0, turnRate: 0, heading: 0)

    private let road: RoadCamera

    init() throws {
        var camera = RoadCamera(zones: try TestDisc.map(.opening, loadStory: false).cameraZones)
        for _ in 0..<120 { camera.update(Self.subject, seconds: Self.step, lens: EventLens()) }
        road = camera
    }

    /// A scene that chooses only the eye leaves the view to the road, and the other way around.
    @Test func roadKeepsThePartThatTheSceneLeaves() {
        let eye = road.pose.position + SIMD3(1.5, 1, 1), target = Self.place + SIMD3(0, 0.3, 0)
        var eyeOnly = road, viewOnly = road
        eyeOnly.apply(.part(SceneShot(eye: eye, cutsEye: true)))
        viewOnly.apply(.part(SceneShot(target: target, cutsTarget: true)))
        #expect(eyeOnly.isDirected && viewOnly.isDirected)

        // The cut counts for one picture.
        #expect(cuts(&eyeOnly) == [true, false])
        #expect(cuts(&viewOnly) == [true, false])
        #expect(simd_distance(eyeOnly.pose.position, eye) < 0.001)
        #expect(simd_distance(viewOnly.pose.position, road.pose.position) < 0.05)
        let way = simd_normalize(target - viewOnly.pose.position)
        #expect(simd_dot(CameraView(viewOnly.pose).forward, way) > 0.9999)
    }

    /// Vc_SetLookAtMatFromBoneCoord shows its view at once, and the camera behind it afterwards.
    @Test func glanceHidesTheCameraForAPicture() {
        var camera = road
        let elsewhere = CameraPose(position: [40, 5, 40], yaw: 1, pitch: 0.2)
        let hidesRoad = camera.glance(from: elsewhere)
        #expect(hidesRoad && camera.pose.position == elsewhere.position)
        #expect(cuts(&camera) == [true, false])
        #expect(camera.pose.position == elsewhere.position)

        let showsRoad = camera.glance(from: nil)
        #expect(showsRoad && cuts(&camera) == [true, false])
        #expect(simd_distance(camera.pose.position, road.pose.position) < 0.05)
    }

    /// Whether each of the next two pictures cuts.
    private func cuts(_ camera: inout RoadCamera) -> [Bool] {
        (0..<2).map { _ in camera.update(Self.subject, seconds: Self.step, lens: EventLens()) }
    }
}
