import SH1Assets
import SHCore
import Testing
import simd
@testable import SH1Game

/// The picture of PAL: 255 lines of 320 pixels, seen from 240 pixels away, with the world stretched by `GsIDMATRIX2`.
@Test func consolePictureHasItsAngles() {
    #expect(PALCamera.stretch == 1.0625)
    // As high as 240 pixels that are as wide as they are high.
    #expect(abs(PALCamera.fov(projection: 240) - 53.130) < 0.001)
    // The road that Cheryl leads him along.
    #expect(abs(PALCamera.fov(projection: 376) - 35.401) < 0.001)
}

/// `vbSetWorldScreenMatrix` is `MulMatrix0(camera, GsIDMATRIX2)`, so the stretch goes along the height of the world and
/// not along the one of the picture.
@Test(arguments: [0, 0.35, 0.9, 1.5, -0.6] as [Float])
func worldIsStretchedBeforeTheCameraTurns(pitch: Float) {
    let pose = CameraPose(position: [12, 3, -40], yaw: 0.7, pitch: pitch), view = CameraView(pose)
    let turn = pose.angles.rotation.inverse
    for way in [SIMD3<Float>(1, 0, 0), [0, 1, 0], [0, 0, 1], [2, -1.5, -8]] {
        let expected = turn.act(way * [1, 1.0625, 1]) * [1, 1, -1]
        #expect(simd_distance(view.place(of: pose.position + way), expected) < 0.0001)
        #expect(simd_distance(view.turn(way), expected) < 0.0001)
        #expect(abs(view.depth(of: pose.position + way) - expected.z) < 0.0001)
    }
}

@Test func placesInThePictureLeadBackToTheWorld() {
    let view = CameraView(CameraPose(position: [12, 3, -40], yaw: -2.1, pitch: 0.8))
    for place in [SIMD3<Float>(0, 0, 1), [0.5, -0.25, 3], [-4, 2, 20]] {
        #expect(simd_distance(view.place(of: view.point(at: place)), place) < 0.0001)
    }
}
