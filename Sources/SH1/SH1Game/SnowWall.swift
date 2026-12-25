import simd

/// A line on the ground that hides the snow on one side of it. In the original's space, Q12 metres.
struct SnowWall: Equatable, Sendable {
    let start, end: SIMD2<Int>

    /// - Parameters:
    ///   - start: X and Z in metres.
    ///   - end: The hidden side is on the left of the way there from ``start``, as X runs to the right and Z up.
    init(_ start: SIMD2<Double>, _ end: SIMD2<Double>) {
        self.init(start: SIMD2<Int>(start * 4096), end: SIMD2<Int>(end * 4096))
    }

    init(start: SIMD2<Int>, end: SIMD2<Int>) {
        self.start = start
        self.end = end
    }

    /// Particle_BoundaryClamp
    func hides(_ point: SIMD2<Int>) -> Bool {
        let a = start &- point, b = end &- point
        return (a.y >> 4) * (b.x >> 4) < (a.x >> 4) * (b.y >> 4)
    }

    /// The same point as far in front of the wall. A wall that does not run north mirrors as if it ran east.
    func mirrored(_ point: SIMD2<Int>) -> SIMD2<Int> {
        start.x == end.x ? [2 * start.x - point.x, point.y] : [point.x, 2 * start.y - point.y]
    }

    func moved(toZ z: Int) -> Self { Self(start: [start.x, z], end: [end.x, z]) }
}
