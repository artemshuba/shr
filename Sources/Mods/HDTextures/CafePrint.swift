import AtomicBase
import CoreImage
import Foundation
import SH1Assets
import SH1Rendering
import SHRendering
import simd

/// A print of the café that is drawn anew: the poster on the wall and those of the pinball machine.
struct CafePrint {
    private static let page = "THRCF2", folder = "Prints"
    /// The poster lies in the other folder as it was drawn. The matrix brings its paper and ink to those of the disc.
    private static let posterFile = "Study-v1.png"
    private static let ink = SIMD3<Double>(0.50, 0.52, 0.72), paper = SIMD3<Double>(16, 15, 6) / 255

    /// "Study, Dammit!"
    static let poster = Self(name: nil, index: 10, size: [1086, 1448], first: [192.5, 0.5], span: [62, 63])
    /// The pinball machine.
    static let all = [
        Self(name: "Band", index: 3, size: [512, 736], first: [0.5, 160.5], span: [63, 63]),
        Self(name: "Field", index: 12, size: [512, 1120], first: [128.5, 128.5], span: [63, 63]),
        Self(name: "Panel", index: 13, size: [768, 640], first: [192.5, 128.5], span: [62, 63]),
        Self(name: "Cabinet", index: cabinet, size: [1600, 512], first: [160.5, 192.5], span: [94, 63]),
    ]
    /// Its palette has two pictures side by side: the coin door left of a texel, and the side of the machine.
    private static let cabinet = 14
    private static let cabinetSide: Float = 160, doorFirst: Float = 96.5, doorSpan: Float = 63
    /// Where both begin on the sheet and how long they are, in pixels.
    private static let doorPixels: (first: Float, length: Float) = (0.5, 511)
    private static let sidePixels: (first: Float, length: Float) = (576.5, 1023)

    /// Of the file. Nil for the poster.
    private let name: String?
    private let index: Int
    /// In pixels.
    private let size: SIMD2<Int>
    /// The middle of the first texel on the page, and how far it is from there to the last.
    private let first, span: SIMD2<Float>

    func surface(in directory: URL) -> RoomDetail.Surface? {
        layer(in: directory).map {
            RoomDetail.Surface(
                TexturePalette(Self.page, index), layer: $0, mode: .replaceColor, coordinates: place)
        }
    }

    private func layer(in directory: URL) -> DeferredTexture? {
        let size = size
        if let name {
            let file = directory.appending(path: Self.folder).appending(path: "\(name).rgba")
            guard LocalPicture.isComplete(file, width: size.x, height: size.y) else { return nil }

            return .raw(file, width: size.x, height: size.y)
        }

        let file = directory.appending(path: Self.posterFile)
        guard LocalPicture.size(of: file) == size else { return nil }

        return DeferredTexture {
            CIImage(contentsOf: file).map { image in
                let pixels = LocalPicture.pixels(of: Self.fit(image), in: image.extent)
                return .generated(TextureAsset(width: size.x, height: size.y, bytes: pixels), colorEncoding: .linear)
            }
        }
    }

    private static func fit(_ poster: CIImage) -> CIImage {
        poster.applyingFilter(
            "CIColorMatrix",
            parameters: [
                "inputRVector": CIVector(x: ink.x, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: ink.y, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: ink.z, w: 0),
                "inputBiasVector": CIVector(x: paper.x, y: paper.y, z: paper.z, w: 0),
            ])
    }

    private func place(of corner: MapScene.Corner, atlas: Atlas) -> SIMD2<Float> {
        let texel = atlas.texel(corner.uv, palette: index)
        var place = (texel - first) / span
        if index == Self.cabinet {
            let isDoor = texel.x < Self.cabinetSide
            let part = isDoor ? Self.doorPixels : Self.sidePixels
            let share = isDoor ? (texel.x - Self.doorFirst) / Self.doorSpan : place.x
            place.x = (part.first + share * part.length) / Float(size.x)
        }
        return place
    }
}
