/// Reads the packets of a scene that draws pieces of pictures itself.
struct PictureFaceReader {
    /// `POLY_FT4`
    private enum Shape {
        static let code: UInt32 = 0x2c, mask: UInt32 = 0xfd
        static let corners: UInt32 = 4, firstCorner: UInt32 = 8, cornerSize: UInt32 = 8, texel: UInt32 = 4
        /// The halfwords behind the first two texels.
        static let palette: UInt32 = 14, page: UInt32 = 22
    }

    /// `s_FsImageDesc`
    private enum Record {
        static let depth: UInt32 = 0, page: UInt32 = 1, texelX: UInt32 = 2, texelY: UInt32 = 3
        static let paletteColumn: UInt32 = 4, paletteRow: UInt32 = 6
    }

    /// The bits of a texture page that tell where it is.
    private static let pageMask = 0x1f
    /// The words from one page to the next one, which hold four texels each if there are 16 colors.
    private static let pageWords = 64, texelsPerWord = 4

    /// The files behind the pictures in the memory of the screen, by the addresses of their records.
    let pictures: [UInt32: Int]
    let memory: ConsoleMemory

    /// In the order in which the chip draws them. The letters lie over the whole picture.
    func read() -> [PictureFace] {
        let table = DrawingTable(memory: memory)
        return (table.world() + table.cover()).compactMap { entry in
            guard memory.word(entry.address &+ 4) >> 24 & Shape.mask == Shape.code else { return nil }

            return record(of: entry.address).map { face(at: entry.address, record: $0) }
        }
    }

    /// The picture whose colors a packet has, and whose first page is the nearest one before its own.
    private func record(of packet: UInt32) -> UInt32? {
        let palette = memory.half(packet &+ Shape.palette)
        let page = Int(memory.half(packet &+ Shape.page)) & Self.pageMask
        return pictures.keys.filter { self.palette(of: $0) == palette && self.page(of: $0) <= page }
            .max { (self.page(of: $0), $0) < (self.page(of: $1), $1) }
    }

    private func page(of record: UInt32) -> Int { Int(memory.byte(record &+ Record.page)) & Self.pageMask }

    /// `getClut`
    private func palette(of record: UInt32) -> UInt16 {
        memory.half(record &+ Record.paletteRow) << 6 | memory.half(record &+ Record.paletteColumn) >> 4 & 0x3f
    }

    private func face(at packet: UInt32, record: UInt32) -> PictureFace {
        let pages = Int(memory.half(packet &+ Shape.page)) & Self.pageMask - page(of: record)
        let width = Self.pageWords * Self.texelsPerWord >> Int(memory.byte(record &+ Record.depth))
        let origin = SIMD2(
            pages * width - Int(memory.byte(record &+ Record.texelX)), -Int(memory.byte(record &+ Record.texelY)))

        let corners = (0..<Shape.corners).map { index in
            let point = packet &+ Shape.firstCorner &+ index * Shape.cornerSize, texel = point &+ Shape.texel
            return PictureFace.Corner(
                point: [memory.signedHalf(point), memory.signedHalf(point &+ 2)],
                texel: origin &+ [Int(memory.byte(texel)), Int(memory.byte(texel &+ 1))])
        }
        let color = packet &+ 4
        return PictureFace(
            file: pictures[record] ?? 0,
            light: [Int(memory.byte(color)), Int(memory.byte(color &+ 1)), Int(memory.byte(color &+ 2))],
            corners: corners)
    }
}
