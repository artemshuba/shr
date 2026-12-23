import SHCore
import SH1Assets

/// Where Harry and the camera are when a sound starts.
struct CombatListener: Sendable {
    var player: SIMD3<Float>
    var camera: CameraPose

    func sound(_ sample: CombatSound.Sample, at point: SIMD3<Float>, volume: Int, pitch: Int? = nil) -> CombatSound {
        CombatSound(sample, at: point, volume: volume, pitch: pitch, player: player, camera: camera)
    }
}
