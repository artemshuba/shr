import simd

/// The pixel that shLensFlareSetLightSeed draws at the lamp, and what the packets in front of it make of it. The flare
/// shows while the pixel is still white in the finished picture. Colors have five bits.
struct WhitePixel {
    /// What a packet does to the picture.
    enum Paint: Equatable {
        case replaces(SIMD3<Int>)
        case adds(SIMD3<Int>)
        case subtracts(SIMD3<Int>)

        /// Nothing is brighter than white, so a packet that adds cannot change it.
        var changesWhite: Bool {
            switch self {
            case .replaces(let color): color != WhitePixel.white
            case .adds: false
            case .subtracts(let color): color != .zero
            }
        }
    }

    struct Layer {
        /// From the eye, in metres.
        let depth: Float
        let paint: Paint
    }

    private static let white = SIMD3<Int>(repeating: 31)

    private var color = white

    /// - Parameter layers: In any order. Those of one depth are drawn as they come.
    static func staysWhite(under layers: [Layer]) -> Bool {
        var pixel = WhitePixel()
        for layer in layers.sorted(by: { $0.depth > $1.depth }) { pixel.draw(layer.paint) }
        return pixel.color == white
    }

    /// A texel under the color of a packet, where 128 keeps it. The renderer leaves the dither out too.
    static func modulated(_ texel: SIMD3<Int>, by color: SIMD3<Int>) -> SIMD3<Int> {
        pointwiseMin(white, (texel &* color) &>> 7)
    }

    /// The texel in an image that widens five bits to eight, or `nil` where it is transparent.
    static func texel(_ rgba: [UInt8], width: Int, at place: SIMD2<Int>) -> SIMD3<Int>? {
        let index = (place.y * width + place.x) * 4
        return texel([rgba[index], rgba[index + 1], rgba[index + 2], rgba[index + 3]])
    }

    /// See ``texel(_:width:at:)``.
    static func texel(_ rgba: SIMD4<UInt8>) -> SIMD3<Int>? {
        guard rgba.w != 0 else { return nil }

        func channel(_ value: UInt8) -> Int { (Int(value) * 31 + 127) / 255 }
        return [channel(rgba.x), channel(rgba.y), channel(rgba.z)]
    }

    private mutating func draw(_ paint: Paint) {
        switch paint {
        case .replaces(let next): color = next
        case .adds(let light): color = pointwiseMin(color &+ light, Self.white)
        case .subtracts(let shade): color = pointwiseMax(color &- shade, .zero)
        }
    }
}
