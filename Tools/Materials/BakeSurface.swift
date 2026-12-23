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
        let meters, strength, fractureStrength, detailStrength, darkening: Float
    }

    struct Finish: Decodable {
        let meters, grainMillimeters, crackMillimeters, dryRoughness, wetRoughness: Float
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

func bake(_ spec: Definition, directory: URL) throws {
    let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    let finish = spec.pbr
    let span = finish.grainMillimeters + finish.crackMillimeters
    guard !spec.sheet.contains("/"), spec.sheet.hasSuffix(".png"),
        let image = CIImage(contentsOf: directory.appending(path: spec.sheet)),
        (64...2048).contains(image.extent.height), image.extent.width == image.extent.height * 2,
        (0.01...100).contains(finish.meters), spec.detailMeters >= 0.01, spec.wear.meters >= finish.meters,
        (0...50).contains(finish.grainMillimeters), (0...100).contains(finish.crackMillimeters), span > 0,
        (0...1).contains(finish.dryRoughness), (0...1).contains(finish.wetRoughness)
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
    var moisture = Grid(size: 96)
    for y in 0..<moisture.size {
        for x in 0..<moisture.size {
            let p = SIMD2(Float(x), Float(y)) / Float(moisture.size)
            var mean: Float = 0
            for j in -2...2 {
                for i in -2...2 {
                    let q = p + SIMD2(Float(i), Float(j)) * 0.009
                    mean += wear.tile(q - floor(q), span: 0.73)
                }
            }
            moisture[x, y] = mean / 25
        }
    }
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
            let worn = wear.tile(uv, span: finish.meters / spec.wear.meters)
            let crack = 1 - smoothstep(Float(0.20), 0.36, worn)
            let aggregate = min(1, max(0, 0.5 + detail * 3))
            let depth = finish.crackMillimeters * crack + finish.grainMillimeters * (1 - aggregate)
            height[x, y] = 1 - depth / span
            let weather = min(1.25, max(0.55, 1 + spec.wear.strength * (worn - neutral)))
            let contrast = max(0, 1 + spec.wear.detailStrength * detail)
            tone[x, y] = contrast * weather * (1 - spec.wear.fractureStrength * crack)
            let mean = moisture.sample(SIMD2(uv.y, 1 - uv.x))
            wetness[x, y] = 1 - smoothstep(Float(0.405), 0.455, mean + detail * 0.06)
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
        let value = tone[x, y] * (1 - spec.wear.darkening * wetness[x, y])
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
