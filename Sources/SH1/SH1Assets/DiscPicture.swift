import Foundation

/// A rectangle cut from a picture on the disc, in the colors of one palette.
package struct DiscPicture: Sendable {
    /// The alpha of a color that is mixed with what is behind it.
    package static let seeThrough: UInt8 = 128
    /// The bit that marks such a color.
    private static let mixedBit = 0x8000

    package let width, height: Int
    /// RGBA. Clear where the original draws nothing, and ``seeThrough`` where it lets half of what is behind through.
    package let rgba: [UInt8]

    /// - Parameters:
    ///   - data: A TIM with 16 or 256 colors.
    ///   - origin: The upper left corner in texels.
    ///   - mixes: Whether the shapes with this picture mix the colors that are marked for it.
    fileprivate init(
        _ data: Data, palette: Int, origin: SIMD2<Int>, size: SIMD2<Int>, mixes: Bool = false
    ) throws {
        try data.check(0, 20)
        let mode = data.u32(4), colors = mode == 9 ? 256 : 16
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        let words = data.u16(block + 8), rows = data.u16(block + 10)
        let texelsPerByte = colors == 256 ? 1 : 2
        guard data.u32(0) == 16, mode == 8 || mode == 9, palette >= 0,
            20 + (palette + 1) * colors * 2 <= block,
            origin.min() >= 0, size.min() > 0,
            origin.x + size.x <= words * 2 * texelsPerByte, origin.y + size.y <= rows
        else { throw FormatError("Unexpected picture format or area.") }
        try data.check(block + 12, words * 2 * rows)

        var pixels = [UInt8]()
        pixels.reserveCapacity(size.x * size.y * 4)
        for y in origin.y..<origin.y + size.y {
            for x in origin.x..<origin.x + size.x {
                let byte = data.u8(block + 12 + y * words * 2 + x / texelsPerByte)
                let index = colors == 256 ? byte : (byte >> (x % 2 * 4)) & 15
                let color = data.u16(20 + (palette * colors + index) * 2)
                for shift in [0, 5, 10] { pixels.append(UInt8(((color >> shift) & 31) * 255 / 31)) }
                pixels.append(color == 0 ? 0 : mixes && color & Self.mixedBit != 0 ? Self.seeThrough : 255)
            }
        }
        width = size.x
        height = size.y
        rgba = pixels
    }

    /// The size of a TIM in texels.
    fileprivate static func size(of data: Data) throws -> SIMD2<Int> {
        try data.check(0, 12)
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        return SIMD2(data.u16(block + 8) * (data.u32(4) == 9 ? 2 : 4), data.u16(block + 10))
    }

    init(width: Int, height: Int, rgba: [UInt8]) {
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    /// The same picture without the columns behind the first ones.
    func leading(columns: Int) -> Self {
        guard width > columns else { return self }

        let line = 4 * columns
        let pixels = (0..<height).flatMap { rgba[4 * $0 * width..<4 * $0 * width + line] }
        return Self(width: columns, height: height, rgba: pixels)
    }

    /// The same picture with one more row at the bottom.
    func addingRow(gray: UInt8) -> Self {
        let row = (0..<width).flatMap { _ -> [UInt8] in [gray, gray, gray, .max] }
        return Self(width: width, height: height + 1, rgba: rgba + row)
    }
}

extension Library {
    /// The files TIPS_E01.TIM to TIPS_E15.TIM, and those with the letters of the other languages.
    private static let tipCount = 15
    private static let tipSize = SIMD2(320, 240)

    /// The hints after Harry's death, in the order of the files.
    func tips(in language: TextLanguage) throws -> [DiscPicture] {
        try (1...Self.tipCount).map {
            try picture(
                "TIM/TIPS_\(language.tipLetter)\($0 < 10 ? "0" : "")\($0).TIM", origin: .zero, size: Self.tipSize)
        }
    }

    /// A whole picture.
    func picture(_ path: String, palette: Int = 0, mixes: Bool = false) throws -> DiscPicture {
        let data = try file(path)
        return try DiscPicture(
            data, palette: palette, origin: .zero, size: DiscPicture.size(of: data), mixes: mixes)
    }

    /// - Parameters:
    ///   - path: The folder, name and type, such as `TIM/BG_ETC.TIM`.
    ///   - origin: The upper left corner of the wanted part in texels.
    ///   - mixes: Whether the shapes with this picture mix the colors that are marked for it.
    package func picture(
        _ path: String, palette: Int = 0, origin: SIMD2<Int>, size: SIMD2<Int>, mixes: Bool = false
    ) throws -> DiscPicture {
        try DiscPicture(file(path), palette: palette, origin: origin, size: size, mixes: mixes)
    }
}
