import SH1Assets
import simd

/// The star that shines far away at the end of MAP7_S03, func_800D82AC and func_800D8454: three wheels of spikes and a
/// disc of light. All of it adds to the picture.
struct StarShape {
    /// A corner of a triangle, in pixels from the middle of the star, with its color.
    struct Corner {
        let place: SIMD2<Float>
        let color: SIMD3<Float>
    }

    /// Spikes around the middle, func_800D7F2C.
    private struct Wheel {
        let count: Int
        /// How long a spike is and where the notch between two of them is, by the size of the star.
        let tip, notch: Float
        /// In the middle.
        let color: SIMD3<Float>
    }

    /// func_800D822C. The size in pixels is the distance of the screen times the scale by the place in the ordering
    /// table, of which a metre has 64. A star that is larger than the last one does not shine.
    static let scale: Float = 200, tableDepth: Float = 64, largest: Float = 100
    /// How far away it is drawn: place 300 of the ordering table. Metres
    static let depth: Float = 300 / 32

    private static let turning = Wheel(count: 16, tip: 5000 / 4096, notch: 3000 / 4096, color: [20, 20, 20] / 255)
    private static let resting = Wheel(count: 12, tip: 5000 / 4096, notch: 3000 / 4096, color: [20, 20, 20] / 255)
    private static let cross = Wheel(count: 4, tip: 15000 / 4096, notch: 1500 / 4096, color: [32, 32, 16] / 255)
    /// 4096 units a turn.
    private static let crossAngle = -512
    private static let sectors = 32, rings = 8
    /// The disc by the size of the star.
    private static let disc: Float = 1.5

    /// The colors of the disc from its middle outwards.
    private let colors: [SIMD3<Float>]

    init(colors: [SIMD3<UInt8>]) {
        self.colors = (0...Self.rings).map { SIMD3<Float>(colors[(Self.rings - $0) * 25]) / 255 }
    }

    /// The triangles, three corners each.
    ///
    /// - Parameters:
    ///   - size: In pixels.
    ///   - angle: How far the first wheel has turned, 4096 units a turn.
    func corners(size: Float, angle: Int) -> [Corner] {
        spikes(of: Self.turning, size: size, angle: angle) + spikes(of: Self.resting, size: size, angle: 0)
            + spikes(of: Self.cross, size: size, angle: Self.crossAngle) + disc(size: size * Self.disc)
    }

    private func spikes(of wheel: Wheel, size: Float, angle: Int) -> [Corner] {
        let half = Float.pi / Float(wheel.count), start = Float(angle) * .pi / 2048
        let middle = Corner(place: .zero, color: wheel.color)
        return (0..<wheel.count).flatMap { index in
            let first = start + half * 2 * Float(index)
            let notch = Corner(place: Self.way(first) * wheel.notch * size, color: .zero)
            let tip = Corner(place: Self.way(first + half) * wheel.tip * size, color: .zero)
            let next = Corner(place: Self.way(first + half * 2) * wheel.notch * size, color: .zero)
            // The two halves of a packet with the notch, the middle, the tip and the next notch.
            return [notch, middle, tip, tip, middle, next]
        }
    }

    private func disc(size: Float) -> [Corner] {
        (0..<Self.sectors).flatMap { sector in
            let ways = [sector, sector + 1].map { Self.way(Float($0) * 2 * .pi / Float(Self.sectors)) }
            return (0..<Self.rings).flatMap { ring -> [Corner] in
                let corners = [ring, ring + 1].flatMap { step in
                    ways.map { Corner(place: $0 * size * Float(step) / Float(Self.rings), color: colors[step]) }
                }
                return [corners[0], corners[1], corners[2], corners[2], corners[1], corners[3]]
            }
        }
    }

    /// Down is positive on the screen.
    private static func way(_ angle: Float) -> SIMD2<Float> { [sin(angle), cos(angle)] }
}
