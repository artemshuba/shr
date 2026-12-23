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

    /// Sfx_WithFalloffAndPitchPlay for a sound that loops at the table volume of 127. It fades evenly with the distance.
    /// - Parameters:
    ///   - volume: Q8 at the source.
    ///   - range: Metres to where it is silent.
    init(loopAt source: SIMD3<Float>, volume: Int, range: Float, player: SIMD3<Float>, camera: CameraPose) {
        let lost = Int(Float(volume) * simd_distance(source, player) / range)
        let attenuation = min(255, 255 - volume + lost)
        let level = 127 - 127 * attenuation / 255
        let balance = Self.pan(source, camera)

        self.volume = 255 - attenuation
        self.balance = balance
        left = max(0, level - (level * max(0, balance)) >> 7)
        right = max(0, level - (level * max(0, -balance)) >> 7)
        fine = 0
    }
}
