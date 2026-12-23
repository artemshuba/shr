import SHCore
import simd

extension CombatMix {
    private static let fullVolume = 127
    /// Q8(0.5) at the source, before the distance.
    private static let storyVolume = 128
    /// EUR g_Vab_InfoTable.volumeMin of entries 1354 and 1355.
    package static let storyTrim = -20

    /// Sfx_WithFlagsPlay as the callbacks of MAP0_S00 use it: half volume, fading with the distance.
    /// - Parameter trim: The entry's g_Vab_InfoTable.volumeMin.
    init(storySoundAt source: SIMD3<Float>, trim: Int = storyTrim, player: SIMD3<Float>, camera: CameraPose) {
        self.init(
            source: source, volume: Self.storyVolume, pitch: nil, trim: trim, player: player,
            camera: camera)
    }

    /// Sd_SfxPlay with a Q8 attenuation that the caller has already chosen.
    package init(attenuation: Int, balance: Int = 0, trim: Int = 0) {
        let level = Self.fullVolume + trim
        let value = level - level * attenuation / 255
        volume = 255 - attenuation
        self.balance = balance
        left = value - ((value * max(0, balance)) >> 7)
        right = value - ((value * max(0, -balance)) >> 7)
        fine = 0
    }

    /// Sfx_WithFalloffAndPitchPlay for a sound that loops at the table volume of 127. It fades evenly with the distance.
    /// - Parameters:
    ///   - volume: Q8 at the source.
    ///   - range: Metres to where it is silent.
    init(loopAt source: SIMD3<Float>, volume: Int, range: Float, player: SIMD3<Float>, camera: CameraPose) {
        let lost = Int(Float(volume) * simd_distance(source, player) / range)
        self.init(attenuation: min(255, 255 - volume + lost), balance: Self.pan(source, camera))
    }
}
