import AtomicBase
import Foundation
import SH1Rendering
import SHRendering
import simd

/// One repainted page of the disc in the player's folder. All of its palettes share the picture.
struct PageSheet: Decodable {
    struct Layer: Decodable {
        let palette: Int
        /// Brings the picture to the colors of the palette.
        let gain: SIMD3<Float>
    }

    private static let folder = "Atlases", index = "index.json", townIndex = "town.json"
    private static let crown = "BG_ETC-v1.png"
    /// How large a page can be, in texels of the disc.
    private static let pageSides = 1...256
    /// How much sharper than the disc a sheet is at least.
    private static let leastScale = 2
    private static let gainLimit: Float = 2
    private static let paletteCount = 64
    private static let widestFeather = 16

    /// Of the surface.
    let name: String
    let page, file: String
    /// Of the page on the disc.
    let width, height: Int
    /// The texels that several palettes use for different things. They stay as on the disc.
    let overlap: [Int]
    /// Rectangles that stay as on the disc, such as lettering. The last two numbers are the first texel outside.
    let protect: [SIMD4<Int>]
    /// The texels around a protected rectangle in which the picture fades in.
    let feather: Int?
    let layers: [Layer]
    /// The palettes that keep the colors of the disc and take only the fine contrast.
    let detailOnly: [Int]?

    /// Those that replace the color, then those that add contrast.
    var bindings: [Layer] { layers + (detailOnly ?? []).map { Layer(palette: $0, gain: .one) } }

    private var isValid: Bool {
        !name.isEmpty && file.hasSuffix(".png") && !file.contains("/")
            && Self.pageSides.contains(width) && Self.pageSides.contains(height)
            && (0...Self.widestFeather).contains(feather ?? 0)
            && overlap.allSatisfy { (0..<width * height).contains($0) }
            && protect.allSatisfy { area in
                0 <= area.x && area.x < area.z && area.z <= width && 0 <= area.y && area.y < area.w && area.w <= height
            }
    }

    // MARK: - Reading

    /// The surfaces of the sheets that fit the pages of a map.
    ///
    /// - Parameters:
    ///   - road: The repainted asphalt, for the places where the road of the old town breaks off.
    ///   - counter: The picture of the café's counter, which the old town shows behind the window.
    static func surfaces(
        in directory: URL, pages: Set<String>, isTown: Bool, road: DeferredTexture? = nil,
        counter: DeferredTexture? = nil
    ) -> [PageSurface] {
        let folder = directory.appending(path: Self.folder)
        let sheets = (isTown ? [index, townIndex] : [index]).flatMap { name -> [Self] in
            let data = try? Data(contentsOf: folder.appending(path: name))
            return data.flatMap { try? JSONDecoder().decode([Self].self, from: $0) } ?? []
        }
        let known = sheets.filter { pages.contains($0.page) && $0.isValid && $0.fits(folder) }
        let pictures = Dictionary(known.map { ($0.file, $0.picture(in: folder)) }) { first, _ in first }

        return known.flatMap { sheet -> [PageSurface] in
            let mask = DeferredTexture { sheet.mask.map { .generated($0, colorEncoding: .linear) } }
            return sheet.bindings.filter(isValid).compactMap { layer in
                guard let picture = pictures[sheet.file] else { return nil }

                if isTown, let counter, TexturePalette(sheet.page, layer.palette) == CafePicture.counter {
                    return PageSurface(sheet: sheet, layer: layer, repair: .counter, picture: counter, mask: mask)
                }

                // Without what it borrows, a palette shows its own sheet as it is.
                let repair = PageRepair(file: sheet.file, palette: layer.palette, isTown: isTown)
                let donor = repair.needsRoad ? road : repair.donor.flatMap { pictures[$0] }
                let isComplete =
                    (donor != nil || repair.donor == nil && !repair.needsRoad)
                    && repair.companions.isSubset(of: sheet.layers.filter(isValid).map(\.palette))
                return PageSurface(
                    sheet: sheet, layer: layer, repair: isComplete ? repair : .none, picture: picture,
                    mask: donor ?? mask)
            }
        }
    }

    /// The tree crown is a page of its own, without palettes. Nil without a square picture.
    static func treeCrown(in directory: URL) -> TextureAsset? {
        let file = directory.appending(path: folder).appending(path: crown)
        guard let size = LocalPicture.size(of: file), size.x == size.y else { return nil }

        return LocalPicture.texture(file)
    }

    private static func isValid(_ layer: Layer) -> Bool {
        (0..<paletteCount).contains(layer.palette) && layer.gain.min() > 0 && layer.gain.max() <= gainLimit
    }

    /// Whether the picture has the shape of the page.
    private func fits(_ folder: URL) -> Bool {
        guard let size = LocalPicture.size(of: folder.appending(path: file)) else { return false }

        return size.x * height == size.y * width && size.x >= width * Self.leastScale
    }

    private func picture(in folder: URL) -> DeferredTexture {
        let file = folder.appending(path: file)
        return DeferredTexture { LocalPicture.texture(file).map { .generated($0, colorEncoding: .linear) } }
    }

    // MARK: - The mask

    /// How much of the picture each texel of the page shows, from 0 to 255 in red. Nil for a sheet with wrong numbers.
    var mask: TextureAsset? {
        guard isValid else { return nil }

        var shares = [UInt8](repeating: .max, count: width * height)
        for texel in overlap { shares[texel] = 0 }
        for area in protect { protect(area, in: &shares) }
        return TextureAsset(width: width, height: height, bytes: shares.flatMap { [$0, .max, .max, .max] })
    }

    private func protect(_ area: SIMD4<Int>, in shares: inout [UInt8]) {
        let radius = feather ?? 0
        for y in max(0, area.y - radius)..<min(height, area.w + radius) {
            for x in max(0, area.x - radius)..<min(width, area.z + radius) {
                let across = max(0, area.x - x, x - area.z + 1), down = max(0, area.y - y, y - area.w + 1)
                let way = min(1, Double(across * across + down * down).squareRoot() / Double(radius + 1))
                let share = UInt8((Double(UInt8.max) * way * way * (3 - 2 * way)).rounded())
                shares[y * width + x] = min(shares[y * width + x], share)
            }
        }
    }
}
