import Foundation

/// The model, motions and volumes of a Larval Stalker. MAP1_S00, MAP1_S01 and MAP6_S04 hold the same code and the
/// same tables, so MAP1_S00 stands for all of them.
package struct LarvalStalkerAssets: Sendable {
    /// Offsets in MAP1_S00.BIN.
    private enum Offset {
        /// Update function by character ID, 6.
        static let update = 0x1b0
        static let tracks = 0x110b8
        /// The collision rows follow the 19 animation pairs.
        static let shapes = tracks + 19 * 32
    }

    private static let shapeCount = 91
    private static let shapeSize = 20

    package let model: CharacterModel
    package let tracks: EnemyTracks<LarvalStalkerMotion>
    private let shapes: Data

    init(_ library: Library) throws {
        model = try library.model("CLD1")

        let overlay = try library.file("VIN/MAP1_S00.BIN")
        try Self.validate(overlay)
        tracks = try EnemyTracks(overlay, at: Offset.tracks, frames: model.frameCount)
        shapes = overlay.subdata(in: Offset.shapes..<(Offset.shapes + Self.shapeCount * Self.shapeSize))
    }

    static func validate(_ map: Data) throws {
        try map.check(0, Offset.shapes + shapeCount * shapeSize)
        guard map.u32(Offset.update) == 0x800d_0db0 else {
            throw FormatError("Unexpected Larval Stalker update in MAP1_S00.")
        }
    }

    package func shape(_ first: Int, _ second: Int, fraction: Int) -> EnemyShape {
        EnemyShape(shapes, first: first, second: second, fraction: fraction)
    }
}
