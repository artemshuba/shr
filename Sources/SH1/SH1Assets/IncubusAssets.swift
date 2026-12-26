import Foundation

/// The model, motions and tables of the Incubus, the boss at the end of MAP7_S03 for a Harry with the Aglaophotis.
package struct IncubusAssets: Sendable {
    /// Offsets in MAP7_S03.BIN, with the names of the decompilation.
    private enum Offset {
        /// `INCUBUS_ANIM_INFOS`
        static let tracks = 0x23154
        /// `D_800EC8C8`
        static let sounds = 0x23214
        /// `D_800EC8FC`
        static let keySounds = 0x23248
    }

    /// A sound of its body.
    package struct Sound: Equatable, Sendable {
        package let id: Int
        /// Q8
        package let volume: Int
    }

    private static let soundCount = 13
    /// `field_E` of its bolts and sparks picks the first palette.
    private static let palette = 0

    package let model: CharacterModel
    package let tracks: EnemyTracks<IncubusMotion>
    package let lightning: LightningAssets
    /// The sound that begins with each key of its motions. Nil where nothing sounds.
    package let sounds: [Sound?]

    init(_ library: Library, angle: AngleTable) throws {
        model = try library.model("BOS")
        let map = try library.file("VIN/MAP7_S03.BIN")
        tracks = try EnemyTracks(map, at: Offset.tracks, frames: model.frameCount)
        lightning = try LightningAssets(library, map: map, palette: Self.palette, angle: angle)

        try map.check(Offset.sounds, Self.soundCount * 4)
        try map.check(Offset.keySounds, model.frameCount)
        let rows = (0..<Self.soundCount).map { row in
            let start = Offset.sounds + row * 4
            return Sound(id: map.u16(start), volume: map.u16(start + 2))
        }
        let keys = (0..<model.frameCount).map { map.u8(Offset.keySounds + $0) }
        sounds = keys.map { $0 < Self.soundCount ? rows[$0] : nil }

        guard model.jointCount == 23, model.frameCount == 339, rows.allSatisfy({ $0.volume == 255 }),
            keys.allSatisfy({ $0 <= Self.soundCount })
        else { throw FormatError("Unexpected Incubus tables in MAP7_S03.") }
    }
}
