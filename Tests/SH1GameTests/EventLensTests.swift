import SHCore
import Testing
import simd
@testable import SH1Game

/// Vw_AabbVisibleInScreenCheck: 160 pixels to each side at a projection distance of 240, and two more beyond the edge.
/// The camera looks along the native −Z from the middle of the world.
@Test(arguments: [
    (SIMD3(0, 0, -20480), true), (SIMD3(13000, 0, -20480), true), (SIMD3(16000, 0, -20480), false),
    (SIMD3(-16000, 0, -20480), false), (SIMD3(0, 13000, -20480), false), (SIMD3(0, 0, 20480), false),
])
func boxesInThePicture(_ middle: SIMD3<Int>, isShown: Bool) {
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0), half = SIMD3(repeating: 400)
    let view = CameraView(camera).forward, ahead = view.z < 0 ? 1 : -1
    // World Z is the native one turned around.
    let place = SIMD3(middle.x, middle.y, middle.z * -ahead)
    #expect(PALCamera.shows(place &- half, place &+ half, from: camera) == isShown)
}

/// A box around the camera reaches past every side of the picture.
@Test func boxAroundTheCameraIsShown() {
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0), half = SIMD3(repeating: 40960)
    #expect(PALCamera.shows(.zero &- half, half, from: camera))
}
