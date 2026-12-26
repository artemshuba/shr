import Foundation
import simd

/// A 4-bit TIM of any size, with its texels as they are on the disc. ``Atlas`` paints one that fits a texture page.
struct IndexedPicture: Sendable {
    /// Colors in one palette.
    private static let paletteSize = 16
    /// The head of a TIM and that of each of its two blocks, in bytes.
    private static let head = 8, blockHead = 12
    /// The largest picture that the memory of the PS1 holds, in texels.
    private static let largest = SIMD2(4096, 512)

    let width, height: Int
    /// The colors as the PS1 keeps them, palette by palette. Zero is a hole.
    private let colors: [Int]
    /// Numbers of colors, row by row.
    private(set) var indices: [UInt8]

    var palettes: Int { colors.count / Self.paletteSize }

    init(_ data: Data) throws {
        try data.check(0, Self.head + Self.blockHead)
        guard data.u32(0) == 16, data.u32(4) == 8 else { throw FormatError("Expected an indexed 4-bit TIM.") }

        let count = data.u16(Self.head + 8) * data.u16(Self.head + 10), first = Self.head + Self.blockHead
        let block = Self.head + data.u32(Self.head)
        try data.check(first, count * 2)
        try data.check(block, Self.blockHead)
        let width = data.u16(block + 8) * 4, height = data.u16(block + 10)
        guard count > 0, count.isMultiple(of: Self.paletteSize), (1...Self.largest.x).contains(width),
            (1...Self.largest.y).contains(height)
        else { throw FormatError("Invalid TIM dimensions.") }

        let bytes = width * height / 2, start = block + Self.blockHead
        try data.check(start, bytes)
        colors = (0..<count).map { data.u16(first + $0 * 2) }
        indices = (start..<start + bytes).flatMap { [UInt8(data.u8($0) & 15), UInt8(data.u8($0) >> 4)] }
        self.width = width
        self.height = height
    }

    /// RGBA of some columns over the whole height.
    func painted(columns: Range<Int>, palette: Int) -> [UInt8] {
        let first = palette * Self.paletteSize
        let paints = colors[first..<first + Self.paletteSize].map { color in
            [0, 5, 10].map { UInt8((color >> $0 & 31) * 255 / 31) } + [color == 0 ? 0 : 255]
        }
        return (0..<height).flatMap { row in
            indices[(row * width + columns.lowerBound)..<(row * width + columns.upperBound)].flatMap {
                paints[Int($0)]
            }
        }
    }

    /// func_800D1EB8 of MAP6_S02 (PAL 0x800d3c70): every texel becomes the mean of the eight around it, rounded up.
    /// There is nothing around the picture.
    mutating func spread() {
        let last = indices, width = width, height = height
        func row(_ y: Int) -> [Int] {
            guard (0..<height).contains(y) else { return [Int](repeating: 0, count: width) }

            return last[(y * width)..<((y + 1) * width)].map(Int.init)
        }

        for y in 0..<height {
            let rows = [row(y - 1), row(y), row(y + 1)]
            let sums = (0..<width).map { rows[0][$0] + rows[1][$0] + rows[2][$0] }
            for x in 0..<width {
                let sides = (x > 0 ? sums[x - 1] : 0) + (x + 1 < width ? sums[x + 1] : 0)
                indices[y * width + x] = UInt8((sides + sums[x] - rows[1][x] + 7) >> 3)
            }
        }
    }
}
