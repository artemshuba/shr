import Foundation
import simd

/// One tile for each palette row of an indexed PlayStation TIM.
public struct Atlas: Equatable, Sendable {
    /// Colors in one palette row.
    private static let paletteSize = 16

    public let width, height, palettes, columns: Int
    public var atlasWidth: Int { width * columns }
    public var atlasHeight: Int { height * ((palettes + columns - 1) / columns) }
    /// The picture as the disc has it. Two texels share a byte, and the low four bits are the left one.
    ///
    /// A map has more than a hundred pictures with up to 64 palettes, which would take hundreds of megabytes unpacked.
    private let indices: [UInt8]
    /// The palettes one after another, as RGBA bytes in memory order.
    private let colors: [UInt32]
    /// The palettes whose every visible color has the STP bit. An opaque packet writes it to the picture as the
    /// mask bit.
    let maskedPalettes: Set<Int>

    init(_ data: Data) throws {
        try data.check(0, 20)
        let count = data.u16(18)
        guard data.u32(0) == 16, data.u32(4) == 8, data.u16(16) == 16,
            (1...64).contains(count), data.u32(8) == 12 + count * 32
        else {
            throw FormatError("Expected an indexed 4-bit TIM.")
        }
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        let w = data.u16(block + 8) * 4, h = data.u16(block + 10)
        guard (1...256).contains(w), (1...256).contains(h), data.u32(block) == 12 + w * h / 2 else {
            throw FormatError("Invalid TIM dimensions.")
        }
        try data.check(block + 12, w * h / 2)
        width = w
        height = h
        palettes = count
        let cols = Int(Double(count).squareRoot().rounded(.up))
        columns = cols
        maskedPalettes = Set(
            (0..<count).filter { row in
                (0..<16).allSatisfy { index in
                    let color = data.u16(20 + row * 32 + index * 2)
                    return color == 0 || color & 0x8000 != 0
                }
            })
        colors = (0..<count * Self.paletteSize).map { Self.color(data.u16(20 + $0 * 2)) }
        indices = [UInt8](data[(block + 12)..<(block + 12 + w * h / 2)])
    }

    /// The RGBA pixels of the image with all palettes. Unpacks them on every call, so keep the result while reading it.
    public func unpacked() -> [UInt8] {
        Self.tiles(indices: indices, colors: colors, rowBytes: width / 2, height: height, columns: columns)
    }

    /// One RGBA pixel of the image with all palettes, without unpacking the others.
    public func color(at texel: SIMD2<Int>) -> SIMD4<UInt8> {
        let palette = texel.y / height * columns + texel.x / width
        guard palette < palettes else { return .zero }

        let x = texel.x % width, pair = indices[texel.y % height * (width / 2) + x / 2]
        let color = colors[palette * Self.paletteSize + Int(x.isMultiple(of: 2) ? pair & 15 : pair >> 4)]
        return SIMD4(
            UInt8(truncatingIfNeeded: color), UInt8(truncatingIfNeeded: color >> 8),
            UInt8(truncatingIfNeeded: color >> 16), UInt8(truncatingIfNeeded: color >> 24))
    }

    /// The font of the messages, PAL FONT16.TIM.
    static func subtitles(_ data: Data) throws -> Self {
        let font = try Self(data)
        guard font.width == 256, font.height == 96, font.palettes == 1 else {
            throw FormatError("Invalid PAL FONT16 atlas.")
        }

        return font
    }

    /// An RGB555 color as RGBA bytes in memory order. Zero is transparent.
    private static func color(_ value: Int) -> UInt32 {
        func channel(_ shift: Int) -> UInt32 { UInt32(((value >> shift) & 31) * 255 / 31) }
        return value == 0 ? 0 : channel(0) | channel(5) << 8 | channel(10) << 16 | 0xff00_0000
    }

    /// Paints the image once with every palette, `columns` tiles side by side. Tiles left over stay transparent.
    ///
    /// Every load decodes dozens of these. In a debug build, going texel by texel through array subscripts took most
    /// of the loading time, so this looks up both texels of a byte together and writes through pointers.
    private static func tiles(indices: [UInt8], colors: [UInt32], rowBytes: Int, height: Int, columns: Int) -> [UInt8] {
        let palettes = colors.count / paletteSize
        let rows = (palettes + columns - 1) / columns
        let size = rowBytes * columns * height * rows * MemoryLayout<UInt64>.size
        return [UInt8](unsafeUninitializedCapacity: size) { bytes, initialized in
            bytes.initialize(repeating: 0)
            initialized = size

            bytes.withMemoryRebound(to: UInt64.self) { atlas in
                guard let atlas = atlas.baseAddress else { return }
                for palette in 0..<palettes {
                    let first = palette * paletteSize
                    let corner = (palette / columns * height * columns + palette % columns) * rowBytes
                    paint(
                        indices, with: texelPairs(colors[first..<first + paletteSize]), into: atlas + corner,
                        rowBytes: rowBytes, stride: rowBytes * columns)
                }
            }
        }
    }

    /// The two texels that each possible byte stands for. The low four bits are the left one.
    private static func texelPairs(_ palette: ArraySlice<UInt32>) -> [UInt64] {
        let colors = palette.map { UInt64($0) }
        return (0..<256).map { colors[$0 & 15] | colors[$0 >> 4] << 32 }
    }

    /// Paints one tile. `stride` is the length of an atlas row in texel pairs.
    private static func paint(
        _ indices: [UInt8], with pairs: [UInt64], into tile: UnsafeMutablePointer<UInt64>, rowBytes: Int, stride: Int
    ) {
        let height = indices.count / rowBytes
        indices.withUnsafeBufferPointer { indices in
            pairs.withUnsafeBufferPointer { pairs in
                guard let indices = indices.baseAddress, let pairs = pairs.baseAddress else { return }

                for y in 0..<height {
                    let source = indices + y * rowBytes, target = tile + y * stride
                    // Iterating over a range would cost more than the body in a debug build.
                    var x = 0
                    while x < rowBytes {
                        target[x] = pairs[Int(source[x])]
                        x += 1
                    }
                }
            }
        }
    }

    /// The texel at texture coordinates, kept inside the image.
    package func texel(at uv: SIMD2<Float>) -> SIMD2<Int> {
        let x = Int(uv.x * Float(atlasWidth)), y = Int(uv.y * Float(atlasHeight))
        return [min(max(0, x), atlasWidth - 1), min(max(0, y), atlasHeight - 1)]
    }

    package func isOpaque(at uv: SIMD2<Float>) -> Bool {
        color(at: texel(at: uv)).w != 0
    }

    /// The middle of a texel. A few faces name the column behind the last one, which the console never reaches because
    /// it leaves out the far edge of a face.
    func uv(_ x: Int, _ y: Int, _ palette: Int) throws -> SIMD2<Float> {
        guard palette < palettes else { throw FormatError("Unknown palette of a picture.") }

        let x = min(x, width - 1), y = min(y, height - 1)
        return SIMD2(
            (Float(x + palette % columns * width) + 0.5) / Float(atlasWidth),
            (Float(y + palette / columns * height) + 0.5) / Float(atlasHeight))
    }

    /// Whether the rectangle around the places shows a texel that is not drawn. The places are from 0 to 1.
    public func hasHoles(around places: [SIMD2<Float>]) -> Bool {
        guard let first = places.first else { return false }

        let low = places.reduce(first) { simd_min($0, $1) }, high = places.reduce(first) { simd_max($0, $1) }
        func texels(_ low: Float, _ high: Float, of size: Int) -> ClosedRange<Int> {
            let from = min(max(Int(low * Float(size)), 0), size - 1)
            return from...min(max(Int((high * Float(size)).rounded(.up)) - 1, from), size - 1)
        }
        return texels(low.y, high.y, of: atlasHeight).contains { y in
            texels(low.x, high.x, of: atlasWidth).contains { x in color(at: [x, y]).w == 0 }
        }
    }
}
