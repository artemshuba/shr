/// Reads the packets of a scene that draws pieces of pictures itself.
struct PictureFaceReader {
    /// `POLY_FT4`
    private enum Shape {
        static let code: UInt32 = 0x2c, mask: UInt32 = 0xfd
        static let corners: UInt32 = 4, firstCorner: UInt32 = 8, cornerSize: UInt32 = 8, texel: UInt32 = 4
        /// The halfwords behind the first two texels.
        static let palette: UInt32 = 14, page: UInt32 = 22
    }

    /// `SPRT` and the `DR_TPAGE` that tells where its texture is.
    private enum Sprite {
        static let code: UInt32 = 0x64, mixedCode: UInt32 = 0x66, page: UInt32 = 0xe1
        static let point: UInt32 = 8, texel: UInt32 = 12, palette: UInt32 = 14, size: UInt32 = 16
        /// How many palettes a picture with sprites has at most.
        static let palettes = 2
    }

    /// `s_FsImageDesc`
    private enum Record {
        static let depth: UInt32 = 0, page: UInt32 = 1, wordX: UInt32 = 2, texelY: UInt32 = 3
        static let paletteColumn: UInt32 = 4, paletteRow: UInt32 = 6
    }

    /// The bits of a texture page that tell where it is.
    private static let pageMask = 0x1f
    /// How such a page mixes with the picture, in the order of its bits, and the depth without a palette.
    private static let blends: [PictureFace.Blend] = [.averages, .adds, .subtracts], blendShift = 5
    private static let depthMask = 0x180, direct = 0x100
    /// The words from one page to the next one, which hold four texels each if there are 16 colors.
    private static let pageWords = 64, texelsPerWord = 4

    /// The files behind the pictures in the memory of the screen, by the addresses of their records.
    let pictures: [UInt32: Int]
    let memory: ConsoleMemory

    /// In the order in which the chip draws them. The letters lie over the whole picture.
    func read() -> [PictureFace] {
        let table = DrawingTable(memory: memory)
        var page = 0
        return (table.world() + table.cover()).compactMap { entry in
            let word = memory.word(entry.address &+ 4)
            switch word >> 24 {
            case Shape.code, Shape.code | ~Shape.mask & 0xff:
                let page = Int(memory.half(entry.address &+ Shape.page))
                return record(with: memory.half(entry.address &+ Shape.palette), page: page).map {
                    face(at: entry.address, record: $0)
                }
            case Sprite.page:
                page = Int(word & 0xffff)
                return nil
            case Sprite.code: return sprite(at: entry.address, page: page, blend: .covers)
            case Sprite.mixedCode:
                let blend = page >> Self.blendShift & 3
                guard Self.blends.indices.contains(blend) else { return nil }

                return sprite(at: entry.address, page: page, blend: Self.blends[blend])
            default: return nil
            }
        }
    }

    /// The picture with a palette, whose first page is the nearest one before another.
    private func record(with palette: UInt16, page: Int) -> UInt32? {
        let page = page & Self.pageMask
        return pictures.keys.filter { self.palette(of: $0) == palette && self.page(of: $0) <= page }
            .max { (self.page(of: $0), $0) < (self.page(of: $1), $1) }
    }

    private func sprite(at packet: UInt32, page: Int, blend: PictureFace.Blend) -> PictureFace? {
        // A picture of the screen itself has no palette.
        guard page & Self.depthMask < Self.direct else { return nil }

        let colors = memory.half(packet &+ Sprite.palette)
        for palette in 0..<Sprite.palettes where Int(colors) >= palette << 6 {
            guard let record = record(with: colors - UInt16(palette << 6), page: page) else { continue }

            let origin = origin(of: record, page: page)
            let point = SIMD2(
                memory.signedHalf(packet &+ Sprite.point), memory.signedHalf(packet &+ Sprite.point &+ 2))
            let texel =
                origin &+ [Int(memory.byte(packet &+ Sprite.texel)), Int(memory.byte(packet &+ Sprite.texel &+ 1))]
            let size = SIMD2(Int(memory.half(packet &+ Sprite.size)), Int(memory.half(packet &+ Sprite.size &+ 2)))
            return PictureFace(
                file: pictures[record] ?? 0, palette: palette, light: light(of: packet), blend: blend,
                corners: [.zero, [size.x, 0], [0, size.y], size].map {
                    PictureFace.Corner(point: point &+ $0, texel: texel &+ $0)
                })
        }
        return nil
    }

    private func page(of record: UInt32) -> Int { Int(memory.byte(record &+ Record.page)) & Self.pageMask }

    /// `getClut`
    private func palette(of record: UInt32) -> UInt16 {
        memory.half(record &+ Record.paletteRow) << 6 | memory.half(record &+ Record.paletteColumn) >> 4 & 0x3f
    }

    private func face(at packet: UInt32, record: UInt32) -> PictureFace {
        let origin = origin(of: record, page: Int(memory.half(packet &+ Shape.page)))
        let corners = (0..<Shape.corners).map { index in
            let point = packet &+ Shape.firstCorner &+ index * Shape.cornerSize, texel = point &+ Shape.texel
            return PictureFace.Corner(
                point: [memory.signedHalf(point), memory.signedHalf(point &+ 2)],
                texel: origin &+ [Int(memory.byte(texel)), Int(memory.byte(texel &+ 1))])
        }
        return PictureFace(file: pictures[record] ?? 0, light: light(of: packet), corners: corners)
    }

    /// The first texel of a page in the picture of a record.
    private func origin(of record: UInt32, page: Int) -> SIMD2<Int> {
        let pages = page & Self.pageMask - self.page(of: record)
        // Screen_BackgroundImgDraw: a record counts its first column in words, and its first row in texels.
        let texelsPerWord = Self.texelsPerWord >> Int(memory.byte(record &+ Record.depth))
        return [
            (pages * Self.pageWords - Int(memory.byte(record &+ Record.wordX))) * texelsPerWord,
            -Int(memory.byte(record &+ Record.texelY)),
        ]
    }

    private func light(of packet: UInt32) -> SIMD3<Int> {
        let color = packet &+ 4
        return [Int(memory.byte(color)), Int(memory.byte(color &+ 1)), Int(memory.byte(color &+ 2))]
    }
}
