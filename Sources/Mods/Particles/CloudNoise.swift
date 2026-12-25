import AtomicBase
import Foundation

/// A picture of clouds that repeats without a seam. The shaders cut smoke, flames and blood from it.
enum CloudNoise {
    private static let side = 256
    /// Cells of the coarsest layer along the picture.
    private static let cells = 4
    private static let layers = 5

    /// Two independent patterns in red and green.
    static func picture() -> TextureAsset {
        let red = pattern(seed: 11), green = pattern(seed: 47)
        var pixels = [UInt8]()
        pixels.reserveCapacity(side * side * 4)
        for index in 0..<side * side {
            pixels += [UInt8(red[index] * 255), UInt8(green[index] * 255), 0, 255]
        }
        return TextureAsset(width: side, height: side, bytes: pixels)
    }

    /// Layers of smooth noise, each twice as fine and half as strong, stretched to the range from 0 to 1.
    private static func pattern(seed: UInt32) -> [Float] {
        var values = [Float](repeating: 0, count: side * side)
        for layer in 0..<layers {
            let count = cells << layer, strength = pow(0.5, Float(layer))
            for y in 0..<side {
                for x in 0..<side {
                    let place = SIMD2(Float(x), Float(y)) * Float(count) / Float(side)
                    values[y * side + x] += strength * noise(at: place, count: count, seed: seed &+ UInt32(layer))
                }
            }
        }
        let low = values.min() ?? 0, range = (values.max() ?? 1) - low
        return values.map { ($0 - low) / range }
    }

    private static func noise(at place: SIMD2<Float>, count: Int, seed: UInt32) -> Float {
        let cell = SIMD2(Int(place.x), Int(place.y)), share = place - SIMD2(Float(cell.x), Float(cell.y))
        let smooth = share * share * (3 - 2 * share)
        func corner(_ x: Int, _ y: Int) -> Float {
            value(UInt32((cell.x + x) % count), UInt32((cell.y + y) % count), seed)
        }

        let top = corner(0, 0) + (corner(1, 0) - corner(0, 0)) * smooth.x
        let bottom = corner(0, 1) + (corner(1, 1) - corner(0, 1)) * smooth.x
        return top + (bottom - top) * smooth.y
    }

    private static func value(_ x: UInt32, _ y: UInt32, _ seed: UInt32) -> Float {
        var bits = x &* 1_597_334_677 ^ y &* 3_812_015_801 ^ seed &* 2_654_435_761
        bits = (bits ^ bits >> 15) &* 2_246_822_519
        return Float((bits ^ bits >> 13) & 0xffff) / 65535
    }
}
