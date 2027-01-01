import AtomicBase
import Foundation
import SH1Assets
import SH1Rendering
import SHRendering
import simd

/// A picture for one palette of the café or of what stands in it, in the colors of the disc.
struct CafePicture: Decodable {
    /// A folder with its index, and the palettes that somebody has looked through. Others stay as on the disc, since a
    /// generated picture can change faces and lettering.
    private struct Collection {
        let folder: String
        let palettes: [String: Set<Int>]
    }

    private static let index = "index.json"
    /// The room, then the things in it and the street outside.
    private static let collections = [
        Collection(
            folder: "Interior",
            palettes: [
                "THRCF1": [0, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14], "THRCF2": [0, 1, 4, 6, 7, 8],
                "THRCF3": [0, 1, 2, 3, 4, 8, 12, 13, 14], "THRCF4": [1, 2, 3, 4],
            ]),
        Collection(
            folder: "CafeProps",
            palettes: [
                "THRCF1": [10], "THRCF2": [2, 9, 11], "THRCF3": [5, 6, 7, 10, 11], "THRCF4": [0], "TIM00": [1],
                "THR0001F": [0, 1, 2, 3, 4], "THR0003F": [9], "THR0004F": [11],
            ]),
    ]
    /// The side of a page of the disc in texels, and the largest picture in pixels.
    private static let pageSide = 256, widest = 2048, highest = 6144

    /// The floor and the counter are one picture each, laid out in metres. The disc mirrors small tiles there, with the
    /// light painted into them.
    private static let floor = TexturePalette("THRCF1", 0)
    static let counter = TexturePalette("THRCF4", 4)
    private static let floorCorner = SIMD2<Float>(0.5, 264.75), floorSize = SIMD2<Float>(7, 10.5)
    /// The edge of the counter unfolds onto its top.
    private static let counterEdge: Float = 5.6875

    let page: String
    let index: Int
    /// In pixels.
    let width, height: Int
    /// The part of the page that it replaces: the first texel, then the size.
    let bounds: [Int]

    private var palette: TexturePalette { TexturePalette(page, index) }

    private var isValid: Bool {
        bounds.count == 4 && bounds.allSatisfy { (0...Self.pageSide).contains($0) } && bounds[2] > 0 && bounds[3] > 0
            && bounds[0] + bounds[2] <= Self.pageSide && bounds[1] + bounds[3] <= Self.pageSide
            && (1...Self.widest).contains(width) && (1...Self.highest).contains(height)
    }

    static func surfaces(in directory: URL) -> [RoomDetail.Surface] {
        collections.flatMap { collection -> [RoomDetail.Surface] in
            let folder = directory.appending(path: collection.folder)
            guard let data = try? Data(contentsOf: folder.appending(path: index)),
                let pictures = try? JSONDecoder().decode([Self].self, from: data)
            else { return [] }

            return pictures.filter { collection.palettes[$0.page]?.contains($0.index) == true }
                .compactMap { $0.surface(in: folder) }
        }
    }

    /// The picture of the counter, for the old town. It has the same counter behind the window.
    static func counterPicture(in directory: URL) -> DeferredTexture? {
        surfaces(in: directory).first { $0.palette == counter }?.layer
    }

    private func surface(in folder: URL) -> RoomDetail.Surface? {
        let file = folder.appending(path: "\(page)-\(index).png")
        guard isValid, let layer = DeferredTexture.picture(file, width: width, height: height) else { return nil }

        return RoomDetail.Surface(palette, layer: layer, mode: .replaceColor, coordinates: place)
    }

    private func place(of corner: MapScene.Corner, atlas: Atlas) -> SIMD2<Float> {
        let point = corner.position
        switch palette {
        case Self.floor:
            return (SIMD2(point.x, -point.z) - Self.floorCorner) / Self.floorSize
        case Self.counter:
            return [point.x + point.y - Self.counterEdge, (-point.z - Self.floorCorner.y) / Self.floorSize.y]
        default:
            let first = SIMD2(Float(bounds[0]), Float(bounds[1])), size = SIMD2(Float(bounds[2]), Float(bounds[3]))
            return (atlas.texel(corner.uv, palette: index) - first) / size
        }
    }
}
