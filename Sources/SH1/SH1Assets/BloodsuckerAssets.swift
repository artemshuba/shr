import Foundation

/// The model and motions of the Bloodsuckers in the hospital's storeroom, MAP3_S03. Their code computes the
/// collision volume from the head, so the map has no table for it.
package struct BloodsuckerAssets: Sendable {
    /// Offsets in MAP3_S03.BIN.
    private enum Offset {
        /// Update function by character ID, 21.
        static let update = 0x1ec
        static let tracks = 0xc4b8
    }

    /// The last joint of the chain. The volume and the bite follow it.
    package static let head = 14
    private static let pairSize = 32
    private static let pairCount = 15

    package let model: CharacterModel
    package let tracks: EnemyTracks<BloodsuckerMotion>

    init(_ library: Library) throws {
        model = try library.model("ROD")
        guard model.jointCount == Self.head + 1 else { throw FormatError("Unexpected ROD skeleton.") }

        let overlay = try library.file("VIN/MAP3_S03.BIN")
        try Self.validate(overlay)
        tracks = try EnemyTracks(overlay, at: Offset.tracks, frames: model.frameCount)
    }

    static func validate(_ map: Data) throws {
        try map.check(0, Offset.tracks + pairCount * pairSize)
        guard map.u32(Offset.update) == 0x800d_2704 else {
            throw FormatError("Unexpected Bloodsucker update in MAP3_S03.")
        }
    }
}
