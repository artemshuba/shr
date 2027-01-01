import Foundation

/// The pictures of the Twinfeeler's acid and of the ground that it breaks through, side by side in one image.
///
/// The original keeps them on two texture pages. Every sprite is drawn twice, first to take light from the picture and
/// then to add some, and each pass has a palette of its own. twinfeeler.c makes the palettes of the ground from the
/// floor of the hall, so that the marks have its color.
package struct TwinfeelerSprites: Sendable {
    /// One picture. It lies on the image once for each pass.
    package struct Picture: Equatable, Sendable {
        /// Four drops of 64 texels a side, TIM/BLOOD.TIM.
        static let acid = Picture(adding: [0, 0], taking: [128, 0], size: [128, 128])
        /// The cracked floor around a hole, from SPUM602F.
        package static let hole = Picture(adding: [64, 128], taking: [128, 128], size: [64, 64])
        /// The scratch of a leg, from SPUM602F.
        package static let scratch = Picture(adding: [192, 128], taking: [224, 128], size: [32, 33])
        /// The two layers of a cloud of dirt, TEST/WARMTEST.TIM. They only take light.
        package static let dirt = [
            Picture(adding: nil, taking: [0, 128], size: [64, 64]),
            Picture(adding: nil, taking: [0, 192], size: [64, 64]),
        ]

        package let adding: SIMD2<Int>?
        package let taking: SIMD2<Int>
        package let size: SIMD2<Int>

        /// One of the four pictures of a drop.
        package static func drop(_ index: Int) -> Picture {
            let corner = SIMD2(index & 1, (index >> 1) & 1) &* 64
            return Picture(adding: corner, taking: acid.taking &+ corner, size: [64, 64])
        }
    }

    package static let side = 256
    private static let paletteStart = 20
    /// The palette of SPUM602F that the marks come from, and its color that stands for the flat floor.
    private static let floorPalette = 1, floorColor = 7
    /// Where the hole and the scratch are on SPUM602F.
    private static let holeOrigin = SIMD2(0x40, 0x80), scratchOrigin = SIMD2(0xe0, 0xc0)
    /// STP. A color with this bit blends with the picture.
    private static let blends = 0x8000

    /// RGBA
    package let rgba: [UInt8]

    init(_ library: Library) throws {
        let acid = try Atlas(library.file("TIM/BLOOD.TIM"))
        let floor = try Self.floor(library.file("BG/SPUM602F.TIM"))
        let dirt = try Atlas(Self.recolored(library.file("TEST/WARMTEST.TIM"), palettes: [Self.dirtPalette]))
        guard acid.width == 128, acid.height == 128, acid.palettes == 2, floor.width == 256, floor.height == 256,
            dirt.width == 64, dirt.height == 128, dirt.palettes == 1
        else {
            throw FormatError("Unexpected Twinfeeler sprites.")
        }

        var image = [UInt8](repeating: 0, count: Self.side * Self.side * 4)
        func copy(_ atlas: Atlas, _ palette: Int, from origin: SIMD2<Int>, size: SIMD2<Int>, to place: SIMD2<Int>?) {
            guard let place else { return }

            let pixels = atlas.unpacked()
            let tile = SIMD2(palette % atlas.columns * atlas.width, palette / atlas.columns * atlas.height)
            for y in 0..<size.y {
                let source = ((tile.y + origin.y + y) * atlas.atlasWidth + tile.x + origin.x) * 4
                let target = ((place.y + y) * Self.side + place.x) * 4
                image.replaceSubrange(target..<target + size.x * 4, with: pixels[source..<source + size.x * 4])
            }
        }
        for (picture, atlas, origin) in [
            (Picture.acid, acid, SIMD2.zero), (.hole, floor, Self.holeOrigin), (.scratch, floor, Self.scratchOrigin),
        ] {
            copy(atlas, 0, from: origin, size: picture.size, to: picture.adding)
            copy(atlas, 1, from: origin, size: picture.size, to: picture.taking)
        }
        copy(dirt, 0, from: .zero, size: [64, 128], to: Picture.dirt[0].taking)
        rgba = image
    }

    /// func_800D0840. The first palette has what is lighter than the flat floor and the second one what is darker.
    private static func floor(_ tim: Data) throws -> Atlas {
        try tim.check(paletteStart, (floorPalette + 1) * 32)
        let colors = (0..<16).map { tim.u16(paletteStart + floorPalette * 32 + $0 * 2) }
        let flat = channels(colors[floorColor])
        let light = colors.enumerated().map { index, color in
            index < floorColor || color == 0 ? 0 : packed(channels(color) &- flat)
        }
        let dark = colors.enumerated().map { index, color in
            index >= floorColor || color == 0 ? 0 : packed(flat &- channels(color))
        }
        return try Atlas(recolored(tim, palettes: [light, dark]))
    }

    /// The end of func_800D0840, a brown ramp: 0.4 of the red and 0.35 of the other channels.
    private static let dirtPalette =
        [0]
        + (1..<16).map { index in
            packed(SIMD3(index * 2 * 1638, index * 2 * 1433, index * 2 * 1433) &>> 12)
        }

    private static func channels(_ color: Int) -> SIMD3<Int> { SIMD3(color, color >> 5, color >> 10) & 31 }

    private static func packed(_ color: SIMD3<Int>) -> Int {
        let color = color.clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 31))
        return color.x | color.y << 5 | color.z << 10 | blends
    }

    /// The picture with other colors in its first palettes.
    private static func recolored(_ tim: Data, palettes: [[Int]]) throws -> Data {
        var copy = Data(tim)
        let bytes = palettes.joined().flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }
        try copy.check(paletteStart, bytes.count)
        copy.replaceSubrange(paletteStart..<paletteStart + bytes.count, with: bytes)
        return copy
    }
}
