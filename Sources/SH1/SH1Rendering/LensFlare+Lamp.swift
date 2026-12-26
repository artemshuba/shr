import SHCore
import simd

extension LensFlare.View {
    /// - Parameter projection: The distance of the screen in pixels.
    init?(_ lamp: NightStreet.Lamp, in view: CameraView, projection: Float) {
        let axes = simd_float3x3(rows: [view.right, -view.up, view.forward])
        self.init(
            lamp: view.place(of: lamp.position) * [1, -1, 1], beam: axes * lamp.direction, projection: projection)
    }
}
