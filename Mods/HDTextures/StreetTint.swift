import AtomicBase
import SH1Assets
import simd

/// A calm version of a road palette for the physically based materials.
///
/// A texel of the disc page covers about three centimetres. Multiplied over a detailed material, its colored dither
/// reads as noise. This keeps what the page says about the place, which is paint, covers and stains, and drops the
/// dither. The page itself stays as it is for the original look.
struct StreetTint {
    /// In texels. The page is a grid of these tiles, and a stain must not leak into the next one.
    private static let tile = 32
    /// In texels. Wide enough to average the dither of the ground, and narrow for the edges of the paint.
    private static let groundRadius = 5, paintRadius = 1
    /// Asphalt under a cold sky, as a multiplier over the brightness of the page.
    private static let color = SIMD3<Float>(1.08, 1.08, 1.11)
    /// The brightness of the plain tile, for a texel with nothing but paint around it.
    private static let plainGround: Float = 0.155
    /// Raises the rings of the covers above the grain of the new asphalt.
    private static let coverContrast: Float = 2.2

    private let atlas: Atlas
    /// The first texel of the palette in the atlas.
    private let origin: Int
    /// The brightness of every texel, how much of it is paint and how much cover, from 0 to 1.
    private var luminance = [Float]()
    private var paint = [Float]()
    private var cover = [Float]()

    /// The atlas with one palette replaced.
    /// - Parameters:
    ///   - highlights: The green values between which the ground becomes paint.
    ///   - discs: Center, inner and outer radius of the covers, in texels of the page.
    static func calm(_ atlas: Atlas, palette: Int, highlights: SIMD2<Float>?, discs: [SIMD4<Float>]) -> TextureAsset {
        let page = StreetTint(atlas, palette: palette, highlights: highlights, discs: discs)
        return TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: page.bytes())
    }

    private init(_ atlas: Atlas, palette: Int, highlights: SIMD2<Float>?, discs: [SIMD4<Float>]) {
        self.atlas = atlas
        origin = palette / atlas.columns * atlas.height * atlas.atlasWidth + palette % atlas.columns * atlas.width

        let pixels = atlas.unpacked()
        for y in 0..<atlas.height {
            for x in 0..<atlas.width {
                let first = byte(x, y), point = SIMD2(Float(x), Float(y))
                let rgb = SIMD3(Float(pixels[first]), Float(pixels[first + 1]), Float(pixels[first + 2]))
                var covered: Float = 0
                for disc in discs {
                    let distance = simd_distance(point, SIMD2(disc.x, disc.y))
                    covered = max(covered, 1 - simd_smoothstep(disc.z, disc.w, distance))
                }
                luminance.append(simd_dot(rgb / 255, [0.2126, 0.7152, 0.0722]))
                paint.append(highlights.map { simd_smoothstep($0.x, $0.y, rgb.y / 255) } ?? 0)
                cover.append(covered)
            }
        }
    }

    private func bytes() -> [UInt8] {
        let ground = mean(weights: zip(paint, cover).map { 1 - max($0, $1) }, radius: Self.groundRadius)
        let line = mean(weights: paint, radius: Self.paintRadius)
        var bytes = atlas.unpacked()
        for y in 0..<atlas.height {
            for x in 0..<atlas.width {
                let i = y * atlas.width + x, first = byte(x, y)
                let road = simd_mix(ground[i], line[i], paint[i])
                let ring = Self.plainGround + (luminance[i] - Self.plainGround) * Self.coverContrast
                let value = simd_clamp(Self.color * simd_mix(road, ring, cover[i]), .zero, .one) * 255
                for channel in 0..<3 { bytes[first + channel] = UInt8(value[channel].rounded()) }
            }
        }
        return bytes
    }

    private func byte(_ x: Int, _ y: Int) -> Int { (origin + y * atlas.atlasWidth + x) * 4 }

    /// The weighted brightness of the square around each texel, within its tile.
    private func mean(weights: [Float], radius: Int) -> [Float] {
        var sums = zip(luminance, weights).map { SIMD2($0 * $1, $1) }
        sums = blurred(sums, radius: radius, step: 1, lines: atlas.width, count: atlas.width)
        sums = blurred(sums, radius: radius, step: atlas.width, lines: 1, count: atlas.height)
        return sums.map { $0.y > 0.01 ? $0.x / $0.y : Self.plainGround }
    }

    /// One pass of the square, along the rows or the columns.
    /// - Parameters:
    ///   - step: The distance between neighbours along a line.
    ///   - lines: The distance between lines.
    ///   - count: The texels in a line.
    private func blurred(
        _ values: [SIMD2<Float>], radius: Int, step: Int, lines: Int, count: Int
    ) -> [SIMD2<Float>] {
        var result = values
        for line in 0..<values.count / count {
            for i in 0..<count {
                let start = i / Self.tile * Self.tile
                let end = min(start + Self.tile, count) - 1
                var sum = SIMD2<Float>.zero
                for k in max(start, i - radius)...min(end, i + radius) {
                    sum += values[line * lines + k * step]
                }
                result[line * lines + i * step] = sum
            }
        }
        return result
    }
}
