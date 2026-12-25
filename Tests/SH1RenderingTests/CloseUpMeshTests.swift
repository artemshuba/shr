import Testing
import simd
@testable import SH1Rendering

/// Gfx_PickupItemAnimate as the running original draws it: a light from the camera, one from the left and nothing else.
@Test @MainActor func onlyTwoLightsReachACloseUp() {
    #expect(CloseUpMesh.light(on: [0, 0, 1]) == 0 && CloseUpMesh.light(on: [1, 0, 0]) == 0)
    #expect(abs(CloseUpMesh.light(on: [0, 0, -1]) - 1) < 0.001 && CloseUpMesh.light(on: [-1, 0, 0]) == 1)
    #expect(abs(CloseUpMesh.light(on: simd_normalize([-1, 0, -1])) - Float(2).squareRoot()) < 0.01)
}
