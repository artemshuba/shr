import Foundation
import SH1Rendering

/// What the player's folder has for the Café 5to2. Each palette takes the best that is there: a picture of its own, a
/// pattern drawn for it, or one of the four patterns of ``CafePatterns``.
struct CafeArtwork {
    let directory: URL

    /// Nil without any picture. The first surface of a palette wins.
    var detail: RoomDetail? {
        var surfaces = CafePicture.surfaces(in: directory)
        surfaces += CafePrint.all.compactMap { $0.surface(in: directory) }
        let replaced = Set(surfaces.map(\.palette))
        surfaces += CafeDetailSheet.surfaces(in: directory).filter { !replaced.contains($0.palette) }
        surfaces += [CafePrint.poster.surface(in: directory), CafePanelling.surface(in: directory)].compactMap(\.self)
        // The four patterns fill what is left.
        surfaces += CafePatterns(directory: directory).surfaces
        return surfaces.isEmpty
            ? nil : RoomDetail(mod: HDTextures.id, strength: CafePatterns.strength, surfaces: surfaces)
    }
}
