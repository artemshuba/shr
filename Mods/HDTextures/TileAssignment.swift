import AtomicBase
import Foundation
import SH1Rendering
import SHRendering

/// A line of Materials/Tiles.json: which part of a page the player's sheet replaces.
struct TileAssignment: Decodable {
    private static let table = "Tiles"
    private static let paletteCount = 64
    private static let leastSlab = 16

    let page: String
    let palette: Int
    /// The name of the sheet and of the surface.
    let material: String
    let tile: TileStrip?
    let paving: PavingGrid?

    private var isValid: Bool {
        !material.isEmpty && !material.contains("/") && (0..<Self.paletteCount).contains(palette)
            && (tile?.isValid == true && paving == nil || paving?.isValid == true && tile == nil)
    }

    /// The surfaces whose sheets the player has.
    static func surfaces(in directory: URL, pages: Set<String>) -> [TileSurface] {
        guard let url = Bundle.module.url(forResource: table, withExtension: "json", subdirectory: "Materials"),
            let data = try? Data(contentsOf: url), let rows = try? JSONDecoder().decode([Self].self, from: data)
        else { return [] }

        // The palettes of the paving share their sheet.
        var sheets = [String: DeferredTexture]()
        return rows.filter { pages.contains($0.page) && $0.isValid }.compactMap { row in
            row.shape(in: directory, sheets: &sheets).map {
                TileSurface(name: row.material, page: row.page, palette: row.palette, shape: $0)
            }
        }
    }

    private func shape(in directory: URL, sheets: inout [String: DeferredTexture]) -> TileSurface.Shape? {
        let file = directory.appending(path: "\(material).png")
        if let paving {
            guard let size = LocalPicture.size(of: file), Self.isGrid(size, paving) else { return nil }

            let sheet =
                sheets[material]
                ?? DeferredTexture { LocalPicture.texture(file).map { .generated($0, colorEncoding: .linear) } }
            sheets[material] = sheet
            return .paving(paving, sheet)
        }
        guard let tile, let size = tile.size(in: file) else { return nil }

        let strip = DeferredTexture { tile.color(from: file).map { .generated($0, colorEncoding: .linear) } }
        let wear = directory.appending(path: "\(material)-Wear.png")
        let depth = directory.appending(path: "\(material)-Height.png")
        guard tile.displacementScale != nil, tile.scatter?.isValid == true, tile.size(in: wear) == size,
            tile.size(in: depth) == size
        else { return .strip(tile, strip, wear: nil) }

        let worn = DeferredTexture {
            tile.wear(from: wear, depth: depth).map { .generated($0, colorEncoding: .linear) }
        }
        return .strip(tile, strip, wear: worn)
    }

    /// Every slab has smaller copies of its own, so its side has to be a power of two.
    private static func isGrid(_ size: SIMD2<Int>, _ paving: PavingGrid) -> Bool {
        let side = size.x / paving.grid.x
        return side >= leastSlab && side.nonzeroBitCount == 1 && side &* paving.grid == size
    }
}
