import SHCore
import simd

extension CombatMix {
    /// Q8(0.5) at the source, before the distance.
    private static let storyVolume = 128
    /// EUR g_Vab_InfoTable.volumeMin of entries 1354 and 1355.
    static let storyTrim = -20

    /// Sfx_WithFlagsPlay as the callbacks of MAP0_S00 use it: half volume, fading with the distance.
    /// - Parameter trim: The entry's g_Vab_InfoTable.volumeMin.
    init(storySoundAt source: SIMD3<Float>, trim: Int = storyTrim, player: SIMD3<Float>, camera: CameraPose) {
        self.init(
            source: source, volume: Self.storyVolume, pitch: nil, trim: trim, player: player,
            camera: camera)
    }
}
