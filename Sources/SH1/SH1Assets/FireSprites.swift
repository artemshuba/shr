import Foundation

/// The pictures of a burning pit, TIM/FIRE.TIM.
///
/// The game loads it to line 120 of a texture page. The first eight lines hold the sparks, and the flames follow.
package struct FireSprites: Sendable {
    /// The first line of the page that the picture covers.
    package static let firstLine = 120

    /// Both the flames and the sparks use the first palette. The second one is for smoke.
    package let atlas: Atlas

    init(_ data: Data) throws {
        atlas = try Atlas(data)
        guard atlas.width == 128, atlas.height == 136, atlas.palettes == 2 else {
            throw FormatError("Unexpected FIRE sprites.")
        }
    }
}
