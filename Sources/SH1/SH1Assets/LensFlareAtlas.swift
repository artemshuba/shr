import Foundation

/// The three pictures of the flashlight's lens flare from BG_ETC.TIM, side by side. Each has its own palette.
package struct LensFlareAtlas: Sendable {
    package enum Picture: Int, CaseIterable, Sendable {
        case glow, ring, streak

        /// The place on the page, in texels.
        fileprivate var source: (x: Int, y: Int, side: Int, palette: Int) {
            switch self {
            case .glow: (0, 0, 64, 6)
            case .ring: (64, 0, 64, 7)
            case .streak: (32, 64, 32, 5)
            }
        }

        /// The place in the atlas, in texels.
        package var column: Int { rawValue * LensFlareAtlas.cell }
        package var side: Int { source.side }
    }

    package static let cell = 64
    package static let width = cell * Picture.allCases.count, height = cell

    package let rgba: [UInt8]

    init(_ page: Atlas) throws {
        guard page.width >= 128, page.height >= 96, page.palettes > 7 else {
            throw FormatError("BG_ETC has no lens flare.")
        }
        let source = page.unpacked()
        var pixels = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        for picture in Picture.allCases {
            let (x, y, side, palette) = picture.source
            let left = palette % page.columns * page.width + x, top = palette / page.columns * page.height + y
            for row in 0..<side {
                let from = ((top + row) * page.atlasWidth + left) * 4
                let to = (row * Self.width + picture.column) * 4
                pixels.replaceSubrange(to..<(to + side * 4), with: source[from..<(from + side * 4)])
            }
        }
        rgba = pixels
    }
}
