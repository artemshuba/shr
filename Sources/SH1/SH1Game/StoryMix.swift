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
    package init(
        attenuation: Int, balance: Int = 0, trim: Int = 0, fine: Int = 0, source: SIMD3<Float>? = nil
    ) {
        let level = Self.fullVolume + trim
        let value = level - level * attenuation / 255
        volume = 255 - attenuation
        self.balance = balance
        left = value - ((value * max(0, balance)) >> 7)
        right = value - ((value * max(0, -balance)) >> 7)
        self.fine = fine
        self.source = source
    }

    /// The same sound with the volume that the player has chosen: Sd_SeVolumeGet. In mono nothing has a side.
    /// - Parameter volume: Q7.
    func scaled(by volume: Int, isMono: Bool) -> Self {
        CombatMix(
            volume: self.volume, balance: isMono ? 0 : balance, left: ((isMono ? level : left) * volume) >> 7,
            right: ((isMono ? level : right) * volume) >> 7, fine: fine, source: isMono ? nil : source)
    }

    /// Sfx_WithFalloffAndPitchPlay for a sound that loops at the table volume of 127. It fades evenly with the distance.
    /// - Parameters:
    ///   - volume: Q8 at the source.
    ///   - range: Metres to where it is silent.
    ///   - trim: The entry's g_Vab_InfoTable.volumeMin.
    init(
        loopAt source: SIMD3<Float>, volume: Int, range: Float, trim: Int = 0, player: SIMD3<Float>, camera: CameraPose
    ) {
        let lost = volume * Self.coarseDistance(source, player) / Int(range * 4096)
        self.init(
            attenuation: min(255, 255 - volume + lost), balance: Self.pan(source, camera), trim: trim, source: source)
    }

    /// What Sd_SfxAttributesUpdate adds to the note for a pitch, in 1/128 of a semitone.
    static func fine(_ pitch: Int) -> Int {
        CombatMix(
            source: .zero, volume: 0, pitch: pitch, trim: 0, player: .zero,
            camera: CameraPose(position: .zero, yaw: 0, pitch: 0)
        ).fine
    }

    /// Math_Vector3MagCalcSafe: Q12 in steps of 1/64 m.
    private static func coarseDistance(_ source: SIMD3<Float>, _ player: SIMD3<Float>) -> Int {
        let gap = CombatSpace.native(player) &- CombatSpace.native(source)
        let q6 = SIMD3(gap.x >> 6, gap.y >> 6, gap.z >> 6)
        return CombatRoot.whole(q6.x * q6.x + q6.y * q6.y + q6.z * q6.z) << 6
    }
}
