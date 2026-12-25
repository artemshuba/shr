/// The nearest point of one edge of the outline to Harry, sharedFunc_800D4594. Native X and Z in Q12.
struct SplitHeadEdge: Equatable, Sendable {
    typealias Point = SIMD2<Int>

    /// Which part of the edge is the nearest. The raw values are those of the original.
    enum Part: Int, Sendable {
        case start, end, middle
    }

    let distance: Int
    let contact: Point
    let part: Part
    /// Harry is on the outer side of the edge.
    let isOutside: Bool

    init(_ point: Point, from a: Point, to b: Point) {
        let edge = CombatAngles.angle(b.x - a.x, b.y - a.y), normal = GroanerMovement.signed(edge) + 1024
        let x = CombatAngles.sine(normal) >> 2, z = CombatAngles.sine(normal + 1024) >> 2
        isOutside =
            ((point.x - a.x) >> 2) * ((b.y - a.y) >> 2) - ((point.y - a.y) >> 2) * ((b.x - a.x) >> 2) < 1
        /// On which side of the normal through Harry an end is.
        func side(_ end: Point) -> Int { ((end.x - point.x) >> 2) * z - ((end.y - point.y) >> 2) * x }

        if side(a) < 0 {
            distance = Self.length(point &- a)
            contact = a
            part = .start
        } else if side(b) > 0 {
            distance = Self.length(point &- b)
            contact = b
            part = .end
        } else {
            let reach = Self.length(point &- a)
            let angle = CombatAngles.angle(point.x - a.x, point.y - a.y) - edge
            let along = (reach * CombatAngles.sine(angle + 1024)) >> 12
            distance = abs((reach * CombatAngles.sine(angle)) >> 12)
            contact = a &+ GroanerMovement.offset(along, along: edge)
            part = .middle
        }
    }

    private static func length(_ v: Point) -> Int {
        let x = v.x >> 3, z = v.y >> 3
        return Int(Double(x * x + z * z).squareRoot()) << 3
    }
}
