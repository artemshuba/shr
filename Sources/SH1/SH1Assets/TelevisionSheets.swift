/// The pictures of the televisions in the mall in all their palettes, one above the other in one image.
package struct TelevisionSheets: Sendable {
    /// One of the files that func_800D7450 of MAP4_S03 loads, and where that puts it in the memory of the PS1.
    private struct Sheet {
        let file: String
        let page, height, palettes: Int
        /// The first line of the picture in its page, and the line of the first palette.
        let line, paletteLine: Int
    }

    private static let sheets = [
        Sheet(file: "TIM/TV1.TIM", page: 29, height: 256, palettes: 3, line: 0, paletteLine: 496),
        Sheet(file: "TIM/TV2.TIM", page: 26, height: 256, palettes: 2, line: 0, paletteLine: 501),
        Sheet(file: "TIM/TV3.TIM", page: 28, height: 128, palettes: 2, line: 128, paletteLine: 506),
    ]
    /// The number of a palette has its column in the lowest bits.
    private static let columnBits = 6

    package static let width = 256
    package static let height = sheets.map { $0.height * $0.palettes }.reduce(0, +)

    /// RGBA
    package let rgba: [UInt8]

    init(_ library: Library) throws {
        var image = [UInt8]()
        for sheet in Self.sheets {
            let atlas = try Atlas(library.file(sheet.file))
            guard atlas.width == Self.width, atlas.height == sheet.height, atlas.palettes == sheet.palettes else {
                throw FormatError("Unexpected picture of a television.")
            }

            let pixels = atlas.unpacked()
            for palette in 0..<sheet.palettes {
                let x = palette % atlas.columns * atlas.width, y = palette / atlas.columns * atlas.height
                for row in 0..<sheet.height {
                    let start = ((y + row) * atlas.atlasWidth + x) * 4
                    image += pixels[start..<start + Self.width * 4]
                }
            }
        }
        rgba = image
    }

    /// Where the first texel of a page is in the image. Nil for something else than a television.
    ///
    /// - Parameters:
    ///   - page: As a packet names it.
    ///   - palette: The same.
    static func start(page: Int, palette: Int) -> SIMD2<Int>? {
        var top = 0
        for sheet in sheets {
            let row = palette >> columnBits - sheet.paletteLine
            if sheet.page == page, (0..<sheet.palettes).contains(row) {
                return [0, top + row * sheet.height - sheet.line]
            }
            top += sheet.height * sheet.palettes
        }
        return nil
    }
}
