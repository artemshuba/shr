import Dispatch
import Foundation
import SH1Assets
import simd

/// A picture that is put together from the flat shapes of the original's graphics chip.
///
/// Places count from the middle of the picture, with Y down. A finer canvas has several pixels for one of the original.
struct ScreenCanvas {
    typealias Pixel = SIMD4<UInt8>

    /// What a shape does to the picture under it.
    enum Blend { case opaque, average, add, subtract }

    struct Corner {
        /// The left edge of a pixel, and its upper one.
        var point: SIMD2<Float>
        /// From 0 to 255. A picture keeps its colors at ``neutral``.
        var color = Self.neutral
        /// In texels.
        var texel = SIMD2<Float>.zero

        static let neutral = SIMD3<Float>(repeating: 128)
    }

    struct Texture {
        let width, height: Int
        /// The colors hold as much as their alpha says, so that a mix of two is right at the edge of a hole.
        let pixels: [Pixel]

        init(width: Int, height: Int, rgba: [UInt8]) {
            self.width = width
            self.height = height
            pixels = (0..<width * height).map { place in
                let alpha = Int(rgba[place * 4 + 3])
                func weigh(_ channel: Int) -> UInt8 { UInt8(Int(rgba[place * 4 + channel]) * alpha / 255) }
                return Pixel(weigh(0), weigh(1), weigh(2), UInt8(alpha))
            }
        }

        init(_ picture: DiscPicture) { self.init(width: picture.width, height: picture.height, rgba: picture.rgba) }

        subscript(_ low: SIMD2<Int>, _ size: SIMD2<Int>) -> Texture {
            Texture(
                width: size.x, height: size.y,
                pixels: (0..<size.x * size.y).map { pixels[(low.y + $0 / size.x) * width + low.x + $0 % size.x] })
        }

        private init(width: Int, height: Int, pixels: [Pixel]) {
            self.width = width
            self.height = height
            self.pixels = pixels
        }
    }

    /// Color and texel of a corner.
    private typealias Values = SIMD8<Float>

    static let columns = 320
    private static let white: Float = 255
    private static let black = Pixel(0, 0, 0, 255)
    /// Less alpha than this leaves nothing on the picture.
    private static let hole: Float = 1
    private static let chipUnit: Float = 65536
    /// Rows that one thread draws of a picture.
    private static let band = 64

    let width, height: Int
    /// Pixels for one of the original.
    private let scale: SIMD2<Int>
    private let middle: SIMD2<Float>
    private(set) var pixels: [Pixel]
    /// The rows that shapes and pictures can change now.
    private var openRows: Range<Int>

    /// - Parameters:
    ///   - rows: How many rows the picture of the original has.
    ///   - scale: Pixels for one of the original.
    init(rows: Int, scale: SIMD2<Int>) {
        self.scale = scale
        width = Self.columns * scale.x
        height = rows * scale.y
        middle = SIMD2(Float(Self.columns), Float(rows)) / 2
        pixels = [Pixel](repeating: Self.black, count: width * height)
        openRows = 0..<height
    }

    /// Whether pictures are smoothed because they have more pixels here than on the disc.
    var isFine: Bool { scale.x > 1 }

    /// The bytes of all pixels, RGBA.
    var rgba: Data { pixels.withUnsafeBytes { Data($0) } }

    private var factor: SIMD2<Float> { SIMD2<Float>(scale) }

    private func place(_ point: SIMD2<Float>) -> SIMD2<Float> { (point + middle) * factor }

    /// Paints a few rows anew and leaves the others alone.
    ///
    /// - Parameters:
    ///   - rows: Of the original, from the middle of the picture.
    ///   - backdrop: What the rows show before `paint`. It has the same size.
    mutating func repaint(_ rows: Range<Int>, over backdrop: ScreenCanvas, _ paint: (inout ScreenCanvas) -> Void) {
        let top = height / 2 + rows.lowerBound * scale.y, bottom = height / 2 + rows.upperBound * scale.y
        openRows = (0..<height).clamped(to: top..<bottom)
        let place = openRows.lowerBound * width..<openRows.upperBound * width
        pixels.replaceSubrange(place, with: backdrop.pixels[place])
        paint(&self)
        openRows = 0..<height
    }

    // MARK: - Shapes

    mutating func fill(_ low: SIMD2<Float>, _ high: SIMD2<Float>, _ color: SIMD3<Float>, blend: Blend = .opaque) {
        guard blend == .opaque else {
            quad([low, [low.x, high.y], [high.x, low.y], high].map { Corner(point: $0, color: color) }, blend: blend)
            return
        }

        let start = place(low), end = place(high), pixel = Self.pixel(SIMD4(color, Self.white))
        let columns = Self.pixels(from: start.x, to: end.x, limit: width)
        for y in Self.pixels(from: start.y, to: end.y, limit: height).clamped(to: openRows) {
            pixels.withUnsafeMutableBufferPointer {
                $0[y * width + columns.lowerBound..<y * width + columns.upperBound].update(repeating: pixel)
            }
        }
    }

    /// Four corners in the order of the chip: the last two follow the first two on the other side.
    mutating func quad(_ corners: [Corner], texture: Texture? = nil, blend: Blend = .opaque) {
        triangle(corners[0], corners[1], corners[2], texture: texture, blend: blend)
        triangle(corners[1], corners[3], corners[2], texture: texture, blend: blend)
    }

    mutating func triangle(
        _ first: Corner, _ second: Corner, _ third: Corner, texture: Texture? = nil, blend: Blend = .opaque
    ) {
        let corners = [first, second, third], points = corners.map { place($0.point) }
        let along = points[1] - points[0], across = points[2] - points[0]
        let area = along.x * across.y - along.y * across.x
        guard area != 0 else { return }

        let values = corners.map { corner -> Values in
            let shade = texture == nil ? corner.color : corner.color / Corner.neutral
            return [shade.x, shade.y, shade.z, corner.texel.x, corner.texel.y, 0, 0, 0]
        }
        let one = values[1] - values[0], two = values[2] - values[0]
        let right = (one * across.y - two * along.y) / area, down = (two * along.x - one * across.x) / area

        let top = points.map(\.y).min() ?? 0, bottom = points.map(\.y).max() ?? 0
        let rows = Self.pixels(from: top, to: bottom, limit: height).clamped(to: openRows)
        let width = width, smooth = isFine
        pixels.withUnsafeMutableBufferPointer { pixels in
            for y in rows {
                let line = Float(y) + 0.5
                guard let span = Self.span(of: points, at: line) else { continue }

                let columns = Self.pixels(from: span.x, to: span.y, limit: width)
                let first = SIMD2(Float(columns.lowerBound) + 0.5, line) - points[0]
                var value = values[0] + right * first.x
                value += down * first.y
                for x in columns {
                    defer { value += right }
                    let index = y * width + x
                    guard let texture else {
                        pixels[index] = Self.mix(SIMD4(value[0], value[1], value[2], 0), 0, over: pixels[index], blend)
                        continue
                    }

                    let texel = Self.read(texture, at: SIMD2(value[3], value[4]), smooth: smooth)
                    guard texel.w >= Self.hole else { continue }

                    let color = texel * SIMD4(value[0], value[1], value[2], 1)
                    pixels[index] = Self.mix(color, 1 - texel.w / Self.white, over: pixels[index], blend)
                }
            }
        }
    }

    /// The pixels whose middle is between two edges.
    private static func pixels(from low: Float, to high: Float, limit: Int) -> Range<Int> {
        let first = Int((low - 0.5).rounded(.up)).clamped(to: 0, limit)
        return first..<max(first, Int((high - 0.5).rounded(.up)).clamped(to: 0, limit))
    }

    /// Where a triangle begins and ends in a row.
    private static func span(of points: [SIMD2<Float>], at line: Float) -> SIMD2<Float>? {
        var low = Float.infinity, high = -Float.infinity
        for index in 0..<3 {
            let start = points[index], end = points[(index + 1) % 3]
            guard min(start.y, end.y) <= line, line < max(start.y, end.y) else { continue }

            let x = start.x + (end.x - start.x) * (line - start.y) / (end.y - start.y)
            low = min(low, x)
            high = max(high, x)
        }
        return low <= high ? [low, high] : nil
    }

    /// A line, as wide as a pixel of the original.
    mutating func line(from start: SIMD2<Int>, to end: SIMD2<Int>, _ first: SIMD3<Float>, _ last: SIMD3<Float>) {
        let way = SIMD2<Float>(end &- start) * factor, steps = max(1, Int(max(abs(way.x), abs(way.y))))
        for step in 0...steps {
            let share = Float(step) / Float(steps), color = first + (last - first) * share
            let corner = place(SIMD2<Float>(start)) + (way * share).rounded(.toNearestOrAwayFromZero)
            dot(at: SIMD2(Int(corner.x), Int(corner.y)), SIMD4(color, Self.white))
        }
    }

    private mutating func dot(at corner: SIMD2<Int>, _ color: SIMD4<Float>) {
        let pixel = Self.pixel(color)
        let rows = openRows.clamped(to: corner.y..<corner.y + scale.y)
        let columns = (0..<width).clamped(to: corner.x..<corner.x + scale.x)
        for y in rows {
            for x in columns { pixels[y * width + x] = pixel }
        }
    }

    // MARK: - Pictures

    /// A part of a picture that stands upright.
    ///
    /// - Parameters:
    ///   - low: The upper left corner on the canvas.
    ///   - size: On the canvas.
    ///   - origin: The upper left corner in the picture, in texels.
    ///   - extent: In the picture, in texels.
    ///   - shade: What is left of every color, from 0 to 1.
    mutating func draw(
        _ picture: Texture, at low: SIMD2<Float>, size: SIMD2<Float>, from origin: SIMD2<Float>,
        extent: SIMD2<Float>, shade: SIMD3<Float> = .one, blend: Blend = .opaque, smooth: Bool? = nil
    ) {
        let start = place(low), end = place(low + size), smooth = smooth ?? isFine
        var step = extent / (end - start), lead = step / 2
        if !smooth {
            // The chip reads at the corner of a pixel, counts in Q16 and rounds to the next texel.
            step = (step * Self.chipUnit).rounded(.down) / Self.chipUnit
            lead = SIMD2(repeating: 0.5)
        }

        let rows = Self.pixels(from: start.y, to: end.y, limit: height).clamped(to: openRows)
        let columns = Self.pixels(from: start.x, to: end.x, limit: width)
        let width = width, factors = SIMD4(shade, 1), stride = step, inset = lead
        pixels.withUnsafeMutableBufferPointer { pixels in
            // The threads write to rows of their own.
            nonisolated(unsafe) let target = pixels
            DispatchQueue.concurrentPerform(iterations: (rows.count + Self.band - 1) / Self.band) { band in
                let first = rows.lowerBound + band * Self.band
                for y in first..<min(first + Self.band, rows.upperBound) {
                    let v = origin.y + (Float(y) - start.y) * stride.y + inset.y
                    for x in columns {
                        let u = origin.x + (Float(x) - start.x) * stride.x + inset.x
                        let texel = Self.read(picture, at: [u, v], smooth: smooth)
                        guard texel.w >= Self.hole else { continue }

                        let index = y * width + x
                        target[index] = Self.mix(texel * factors, 1 - texel.w / Self.white, over: target[index], blend)
                    }
                }
            }
        }
    }

    @inline(__always)
    private static func read(_ picture: Texture, at place: SIMD2<Float>, smooth: Bool) -> SIMD4<Float> {
        guard smooth else { return texel(picture, Int(place.x), Int(place.y)) }

        let place = place - 0.5, corner = place.rounded(.down), share = place - corner
        let x = Int(corner.x), y = Int(corner.y)
        let upper = simd_mix(texel(picture, x, y), texel(picture, x + 1, y), SIMD4(repeating: share.x))
        let lower = simd_mix(texel(picture, x, y + 1), texel(picture, x + 1, y + 1), SIMD4(repeating: share.x))
        return simd_mix(upper, lower, SIMD4(repeating: share.y))
    }

    @inline(__always)
    private static func texel(_ picture: Texture, _ x: Int, _ y: Int) -> SIMD4<Float> {
        let x = min(max(x, 0), picture.width - 1), y = min(max(y, 0), picture.height - 1)
        return SIMD4<Float>(picture.pixels[y * picture.width + x])
    }

    /// - Parameter gap: How much of the picture shows through a texel, from 0 to 1.
    @inline(__always)
    private static func mix(_ color: SIMD4<Float>, _ gap: Float, over old: Pixel, _ blend: Blend) -> Pixel {
        let under = SIMD4<Float>(old)
        return switch blend {
        case .opaque: pixel(color + under * gap)
        case .average: pixel((color + under) / 2)
        case .add: pixel(under + color)
        case .subtract: pixel(under - color)
        }
    }

    @inline(__always)
    private static func pixel(_ color: SIMD4<Float>) -> Pixel {
        var pixel = Pixel(simd_clamp(color, .zero, SIMD4(repeating: white)))
        pixel.w = .max
        return pixel
    }
}

extension Int {
    fileprivate func clamped(to low: Int, _ high: Int) -> Int { Swift.min(Swift.max(self, low), high) }
}
