import CoreImage
import Foundation
import simd

/// Offline conversion of a pair of grayscale scans to a seamless set of Atomic material maps.
/// Run with an optimized build. No source artwork or output images belong in the app.
struct Definition: Decodable {
    let sheet: String
    let detailMeters, midpoint: Float
    let wear: Wear
    let pbr: Finish

    struct Wear: Decodable {
        let meters, strength, fractureStrength: Float
    }

    struct Finish: Decodable {
        let meters, grainMillimeters, crackMillimeters, dryRoughness, wetRoughness: Float
        /// The contrast of the stones in the color, the share of damp ground, the size of its patches, how gradually
        /// they end and how much darker they are.
        let grainContrast, dampShare, dampMeters, dampEdge, dampDarkening: Float
    }
}

enum BakeError: Error { case arguments, invalidInput }

func mix(_ a: Float, _ b: Float, t: Float) -> Float { a + (b - a) * t }

func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

/// A periodic grid. Filter across the wrap when taking derivatives for the normal map.
struct Grid {
    let size: Int
    var samples: [Float]

    init(size: Int) {
        self.size = size
        samples = Array(repeating: 0, count: size * size)
    }

    subscript(x: Int, y: Int) -> Float {
        get { samples[((y + size) % size) * size + (x + size) % size] }
        set { samples[y * size + x] = newValue }
    }

    func sample(_ p: SIMD2<Float>) -> Float {
        let uv = (p - floor(p)) * Float(size)
        let x = Int(uv.x), y = Int(uv.y)
        let f = uv - floor(uv)
        let top = mix(self[x, y], self[x + 1, y], t: f.x)
        let bottom = mix(self[x, y + 1], self[x + 1, y + 1], t: f.x)
        return mix(top, bottom, t: f.y)
    }

    /// The mean over a square of `radius` samples each way, across the wrap.
    func blurred(radius: Int) -> Grid {
        func pass(_ source: Grid, _ dx: Int, _ dy: Int) -> Grid {
            var result = Grid(size: size)
            for line in 0..<size {
                var sum: Float = 0
                for i in -radius...radius { sum += source[dy * line + dx * i, dx * line + dy * i] }
                for i in 0..<size {
                    result[dy * line + dx * i, dx * line + dy * i] = sum / Float(2 * radius + 1)
                    sum += source[dy * line + dx * (i + radius + 1), dx * line + dy * (i + radius + 1)]
                    sum -= source[dy * line + dx * (i - radius), dx * line + dy * (i - radius)]
                }
            }
            return result
        }
        return pass(pass(self, 1, 0), 0, 1)
    }

    /// The two copies meet in the interior of the scan. Both ends of the tile see the same phase.
    func tile(_ uv: SIMD2<Float>, span: Float) -> Float {
        let phase = (uv - 0.5) * span
        let alternate = (uv - floor(uv + 0.5)) * span
        let t = SIMD2(smoothstep(0.24, 0.48, abs(uv.x - 0.5)), smoothstep(0.24, 0.48, abs(uv.y - 0.5)))
        let a = mix(sample(phase + 0.5), sample([alternate.x + 0.5, phase.y + 0.5]), t: t.x)
        let b = mix(sample([phase.x + 0.5, alternate.y + 0.5]), sample(alternate + 0.5), t: t.x)
        return mix(a, b, t: t.y)
    }
}

/// Smooth noise from 0 to 1 that repeats after `period` metres. The largest of its octaves spans `patch` metres.
func noise(period: Float, patch: Float, octaves: Int = 5, size: Int = 512, seed: UInt64) -> Grid {
    var state = seed
    func random() -> Float {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Float(state >> 40) / Float(1 << 24)
    }

    var result = Grid(size: size), weight: Float = 1, total: Float = 0
    for octave in 0..<octaves {
        var cells = Grid(size: max(2, Int((period / patch).rounded())) << octave)
        for i in cells.samples.indices { cells.samples[i] = random() }
        for y in 0..<size {
            for x in 0..<size {
                let p = SIMD2(Float(x), Float(y)) / Float(size) * Float(cells.size)
                let f = p - floor(p)
                result[x, y] += weight * cells.sample((floor(p) + f * f * (3 - 2 * f)) / Float(cells.size))
            }
        }
        total += weight
        weight *= 0.6
    }
    for i in result.samples.indices { result.samples[i] /= total }
    return result
}

/// Cracks along the borders of irregular cells. The scan is too coarse for them, about a pixel to a crack.
struct Cracks {
    let period: Float
    /// Cells along the period.
    let count: Int
    /// The share of borders that stay whole, and the width of an open one in metres.
    let whole, width: Float
    let seed: UInt32
    /// Bend the borders, by up to `bend` metres.
    let bendX, bendY: Grid
    let bend: Float

    /// The darkness from 0 to 1 at a point of the tile. `openness` narrows the crack down to nothing.
    func depth(_ uv: SIMD2<Float>, openness: Float) -> Float {
        guard openness > 0 else { return 0 }
        let cell = period / Float(count)
        let bent = uv * period + (SIMD2(bendX.sample(uv), bendY.sample(uv)) - 0.5) * 2 * bend
        let p = bent / cell, base = floor(p)
        var first = (distance: Float.infinity, center: SIMD2<Float>.zero, id: UInt32(0)), second = first
        for j in -2...2 {
            for i in -2...2 {
                let id = SIMD2(Int32(base.x) + Int32(i), Int32(base.y) + Int32(j))
                let hash = self.hash(id), center = SIMD2(Float(id.x), Float(id.y)) + jitter(hash)
                let distance = simd_distance_squared(center, p)
                if distance < first.distance {
                    second = first
                    first = (distance, center, hash)
                } else if distance < second.distance {
                    second = (distance, center, hash)
                }
            }
        }

        let border = first.id ^ second.id
        guard unit(border &* 0x9e37_79b1) >= whole else { return 0 }
        let middle = (first.center + second.center) / 2
        let distance = simd_dot(middle - p, simd_normalize(second.center - first.center)) * cell
        let half = width * openness * mix(0.5, 1, t: unit(border &* 0x85eb_ca77)) / 2
        let texel = period / 2048
        // A crack thinner than a texel fades instead of breaking up into dots.
        return min(1, 2 * half / texel) * (1 - smoothstep(half, half + texel, distance))
    }

    private func jitter(_ hash: UInt32) -> SIMD2<Float> { [unit(hash), unit(hash &* 0xc2b2_ae35)] }

    private func hash(_ id: SIMD2<Int32>) -> UInt32 {
        let n = Int32(count), x = UInt32((id.x % n + n) % n), y = UInt32((id.y % n + n) % n)
        var hash = (x &+ y &* 4099 &+ seed) &* 0xcc9e_2d51
        hash = (hash ^ hash >> 15) &* 0x1b87_3593
        return hash ^ hash >> 13
    }

    private func unit(_ hash: UInt32) -> Float {
        let mixed = (hash ^ hash >> 16) &* 0x5bd1_e995
        return Float((mixed ^ mixed >> 13) >> 8) / Float(1 << 24)
    }
}

func bake(_ spec: Definition, directory: URL) throws {
    let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    let finish = spec.pbr
    let span = finish.grainMillimeters + finish.crackMillimeters
    guard !spec.sheet.contains("/"), spec.sheet.hasSuffix(".png"),
        let image = CIImage(contentsOf: directory.appending(path: spec.sheet)),
        (64...2048).contains(image.extent.height), image.extent.width == image.extent.height * 2,
        (0.01...100).contains(finish.meters), spec.detailMeters >= 0.01, spec.wear.meters >= finish.meters,
        (0...50).contains(finish.grainMillimeters), (0...100).contains(finish.crackMillimeters), span > 0,
        (0...1).contains(finish.dryRoughness), (0...1).contains(finish.wetRoughness),
        finish.grainContrast >= 0, (0...1).contains(finish.dampShare), finish.dampMeters > 0, finish.dampEdge > 0,
        (0...1).contains(finish.dampDarkening)
    else { throw BakeError.invalidInput }
    let sourceSize = Int(image.extent.height)
    func scan(_ column: Int) -> Grid {
        let side = sourceSize - 4
        var grid = Grid(size: side)
        let bounds = CGRect(x: column * sourceSize + 2, y: 2, width: side, height: side)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        context.render(image, toBitmap: &pixels, rowBytes: side * 4, bounds: bounds, format: .RGBA8, colorSpace: nil)
        for i in grid.samples.indices { grid.samples[i] = Float(pixels[4 * i + 1]) / 255 }
        return grid
    }

    let grain = scan(0), wear = scan(1)
    // The stains of the scan without its blurry cracks.
    let stains = wear.blurred(radius: 14)
    let moisture = noise(period: finish.meters, patch: finish.dampMeters, seed: 1999)
    let sorted = moisture.samples.sorted()
    let dampLevel = sorted[Int(Float(sorted.count - 1) * finish.dampShare)]
    let bendX = noise(period: finish.meters, patch: 0.6, size: 1024, seed: 7)
    let bendY = noise(period: finish.meters, patch: 0.6, size: 1024, seed: 31)
    let fatigue = noise(period: finish.meters, patch: 2.4, octaves: 3, seed: 1983)
    let tired = fatigue.samples.sorted()[Int(Float(fatigue.samples.count) * 0.86)]
    let long = Cracks(
        period: finish.meters, count: 3, whole: 0.45, width: 0.011, seed: 5, bendX: bendX, bendY: bendY, bend: 0.22)
    let crazed = Cracks(
        period: finish.meters, count: 38, whole: 0.12, width: 0.008, seed: 11, bendX: bendX, bendY: bendY, bend: 0.12)
    let size = 2048
    var height = Grid(size: size)
    var tone = Grid(size: size)
    var wetness = Grid(size: size)
    let neutral = spec.midpoint / 255
    let repeats = ceil(finish.meters / spec.detailMeters)
    for y in 0..<size {
        for x in 0..<size {
            let uv = SIMD2(Float(x), Float(y)) / Float(size)
            let detail =
                grain.tile(uv * repeats - floor(uv * repeats), span: finish.meters / (repeats * spec.detailMeters))
                - neutral
            let worn = stains.tile(uv, span: finish.meters / spec.wear.meters)
            let weak = fatigue.sample(uv)
            let crack = max(
                long.depth(uv, openness: smoothstep(0.30, 0.55, bendY.sample([uv.y, uv.x]))),
                crazed.depth(uv, openness: smoothstep(tired - 0.02, tired + 0.10, weak)))
            let aggregate = min(1, max(0, 0.5 + detail * 3))
            let depth = finish.crackMillimeters * crack + finish.grainMillimeters * (1 - aggregate)
            height[x, y] = 1 - depth / span
            let weather = min(1.25, max(0.55, 1 + spec.wear.strength * (worn - neutral)))
            let contrast = max(0, 1 + finish.grainContrast * detail)
            tone[x, y] = contrast * weather * (1 - spec.wear.fractureStrength * crack)
            // Water leaves the stones first. It thins out over the whole patch, since a clear edge reads as a shadow.
            let level = moisture.sample(uv) + detail * 0.12
            wetness[x, y] = 1 - smoothstep(dampLevel - finish.dampEdge, dampLevel + finish.dampEdge, level)
        }
    }

    let prefix = directory.appending(path: spec.sheet).deletingPathExtension().lastPathComponent
    func write(_ name: String, pixel: (Int, Int) -> SIMD3<Float>) throws {
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let rgb = simd_clamp(pixel(x, y), .zero, SIMD3<Float>(repeating: 1)) * 255
                for c in 0..<3 { bytes[4 * (y * size + x) + c] = UInt8(rgb[c].rounded()) }
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        let map = CIImage(
            bitmapData: Data(bytes), bytesPerRow: size * 4, size: CGSize(width: size, height: size),
            format: .RGBA8, colorSpace: space)
        try context.writePNGRepresentation(
            of: map, to: directory.appending(path: "\(prefix)-\(name).png"), format: .RGBA8, colorSpace: space)
    }

    // Albedo is a linear multiplier with 0.25 representing the original tint.
    try write("Color") { x, y in
        let value = tone[x, y] * (1 - finish.dampDarkening * wetness[x, y])
        return SIMD3(repeating: 0.25 * value * value)
    }
    try write("Height") { x, y in SIMD3(repeating: height[x, y]) }
    let scale = span * 0.001 * Float(size) / (2 * finish.meters)
    try write("Normal") { x, y in
        let du = height[x + 1, y] - height[x - 1, y]
        let dv = height[x, y + 1] - height[x, y - 1]
        // PNG rows run opposite to the Core Image y axis.
        return normalize(SIMD3(-du * scale, dv * scale, 1)) * 0.5 + 0.5
    }
    try write("ORM") { x, y in
        let sum = height[x - 2, y] + height[x + 2, y] + height[x, y - 2] + height[x, y + 2]
        let cavity = max(0, sum * 0.25 - height[x, y])
        let roughness = mix(finish.dryRoughness, finish.wetRoughness, t: wetness[x, y])
        return [max(0.25, 1 - cavity * 2.5), roughness, 0]
    }
}

guard CommandLine.arguments.count == 3 else { throw BakeError.arguments }
let json = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let definition = try JSONDecoder().decode(Definition.self, from: json)
try bake(definition, directory: URL(fileURLWithPath: CommandLine.arguments[2]))
