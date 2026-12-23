import Foundation

/// A picture of paper from the disc: a newspaper or a crumpled note.
package struct PaperPicture: Sendable {
    package enum Kind: Sendable {
        case newspaper, note
    }

    /// A rectangle in texels.
    private struct Area {
        let x, y, width, height: Int
    }

    package let kind: Kind
    package let width, height: Int
    /// RGBA. Clear outside the paper.
    package let rgba: [UInt8]

    /// - Parameter outline: The corners of the paper in texels, for a picture with a background.
    private init(
        _ kind: Kind, _ data: Data, palette: Int = 0, area: Area, outline: [SIMD2<Float>] = []
    ) throws {
        try data.check(0, 20)
        let mode = data.u32(4), colors = mode == 9 ? 256 : 16
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        let words = data.u16(block + 8), rows = data.u16(block + 10)
        let texelsPerByte = colors == 256 ? 1 : 2
        guard data.u32(0) == 16, mode == 8 || mode == 9, palette >= 0,
            20 + (palette + 1) * colors * 2 <= block,
            area.x + area.width <= words * 2 * texelsPerByte, area.y + area.height <= rows
        else { throw FormatError("Unexpected picture of paper.") }
        try data.check(block + 12, words * 2 * rows)

        var pixels = [UInt8]()
        pixels.reserveCapacity(area.width * area.height * 4)
        for y in area.y..<area.y + area.height {
            for x in area.x..<area.x + area.width {
                let byte = data.u8(block + 12 + y * words * 2 + x / texelsPerByte)
                let index = colors == 256 ? byte : (byte >> (x % 2 * 4)) & 15
                let color = data.u16(20 + (palette * colors + index) * 2)
                let isPaper = color != 0 && Self.contains([Float(x) + 0.5, Float(y) + 0.5], in: outline)
                for shift in [0, 5, 10] { pixels.append(UInt8(((color >> shift) & 31) * 255 / 31)) }
                pixels.append(isPaper ? 255 : 0)
            }
        }
        self.kind = kind
        width = area.width
        height = area.height
        rgba = pixels
    }

    /// The two newspapers that Harry can read, and the blank side of a note pinned up on Levin Street.
    static func all(in library: Library) throws -> [PaperPicture] {
        [
            try PaperPicture(
                .newspaper, library.file("TIM/NEWSP1.TIM"), area: Area(x: 78, y: 16, width: 174, height: 208)),
            // This one lies on a dark table beside a magazine.
            try PaperPicture(
                .newspaper, library.file("TIM/NEWSP2.TIM"), area: Area(x: 48, y: 24, width: 176, height: 176),
                outline: [[49, 48], [71, 39], [190, 27], [220, 181], [103, 195], [63, 198], [49, 180]]),
            try PaperPicture(
                .note, library.file("BG/THR0702H.TIM"), palette: 3, area: Area(x: 0, y: 192, width: 128, height: 64)),
        ]
    }

    /// Whether a convex outline contains a point. An empty one contains everything.
    private static func contains(_ point: SIMD2<Float>, in outline: [SIMD2<Float>]) -> Bool {
        outline.indices.allSatisfy { index in
            let a = outline[index], b = outline[(index + 1) % outline.count] - a, p = point - a
            return b.x * p.y - b.y * p.x >= 0
        }
    }
}
