import SH1Assets
import SHCore
import simd

extension CameraPose {
    init(from eye: SIMD3<Float>, to target: SIMD3<Float>) {
        let view = target - eye
        self.init(position: eye, yaw: atan2(view.x, -view.z), pitch: atan2(-view.y, hypot(view.x, view.z)))
    }

    init(_ shot: SceneTrack.Shot) { self.init(from: shot.eye, to: shot.target) }
}
