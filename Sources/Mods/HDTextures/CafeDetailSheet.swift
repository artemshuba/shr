import Foundation
import SH1Assets
import SH1Rendering
import SHRendering

/// The fine grain for a whole page of the café, which keeps the colors of the disc.
struct CafeDetailSheet: Decodable {
    private static let folder = "Atlases", index = "index.json"
    private static let sides = 512...2048
    /// The side of a page of the disc, in texels.
    private static let pageSide: Float = 256
    /// The palettes without photographs and lettering, which a generated picture can change.
    private static let palettes: [String: Set<Int>] = [
        "THRCF1": [4, 6, 7, 8, 9, 11, 12, 13, 14], "THRCF2": [0, 1, 4, 6, 7, 8, 14],
        "THRCF3": [0, 1, 2, 3, 4, 8, 12, 13, 14], "THRCF4": [1],
    ]

    let page, file: String
    /// In pixels.
    let side: Int
    let palettes: [Int]

    static func surfaces(in directory: URL) -> [RoomDetail.Surface] {
        let folder = directory.appending(path: folder)
        guard let data = try? Data(contentsOf: folder.appending(path: index)),
            let sheets = try? JSONDecoder().decode([Self].self, from: data)
        else { return [] }

        return sheets.flatMap { $0.surfaces(from: folder) }
    }

    private func surfaces(from folder: URL) -> [RoomDetail.Surface] {
        let file = folder.appending(path: file)
        guard self.file == "\(page).rgba", Self.sides.contains(side),
            LocalPicture.isComplete(file, width: side, height: side)
        else { return [] }

        let layer = DeferredTexture.raw(file, width: side, height: side)
        return (Self.palettes[page] ?? []).intersection(palettes).sorted().map { index in
            RoomDetail.Surface(TexturePalette(page, index), layer: layer) { corner, atlas in
                atlas.texel(corner.uv, palette: index) / Self.pageSide
            }
        }
    }
}
