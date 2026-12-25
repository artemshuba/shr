import SH1Assets

/// How a bird flies into the crossing in the middle of the town: sharedFunc_800DDA80. Native Q12.
struct AirStreetArrival {
    /// The street that it comes along, by its end of the crossing.
    private enum Side {
        case south, north, west, east
    }

    /// The crossing. Both streets lead away from it.
    private static let x = -8 * 4096...16 * 4096, z = -8 * 4096...8 * 4096
    /// How far from Harry the bird begins.
    private static let distance = 20
    private static let altitude = -8192
    private static let quarter = 1024

    let position: SIMD3<Int>
    let yaw: Int

    /// - Parameter spot: Where the row of the map puts the bird.
    init(harry: SIMD3<Int>, facing: Int, spot: SIMD3<Int>) {
        var side = Self.side(harry, facing: facing), point = SIMD2<Int>.zero
        switch side {
        case .south, .north:
            point.x = Self.clamp((spot.x + harry.x) / 2, to: Self.x)
            if let away = Self.leg(point.x - harry.x) {
                point.y = side == .south ? harry.z + away : harry.z - away
            } else {
                point.y = harry.z
                side = point.x < harry.x ? .west : .east
            }
        case .west, .east:
            point.y = Self.clamp((spot.z + harry.z) / 2, to: Self.z)
            if let away = Self.leg(point.y - harry.z) {
                point.x = side == .west ? harry.x + away : harry.x - away
            } else {
                point.x = harry.x
                side = point.y < harry.z ? .south : .north
            }
        }

        position = [point.x, Self.altitude, point.y]
        yaw =
            switch side {
            case .south: 2 * Self.quarter
            case .north: 0
            case .west: 3 * Self.quarter
            case .east: Self.quarter
            }
    }

    /// Harry in the crossing sees the bird come. Outside, it comes from the crossing's side.
    private static func side(_ harry: SIMD3<Int>, facing: Int) -> Side {
        let right = harry.x - x.upperBound, left = x.lowerBound - harry.x
        let ahead = harry.z - z.upperBound, behind = z.lowerBound - harry.z

        if ahead > 0 {
            if right > 0 { return right > ahead ? .south : .west }
            if left > 0 { return left > ahead ? .south : .east }
            return .south
        }
        if behind > 0 {
            if right > 0 { return right > behind ? .north : .west }
            if left > 0 { return left > behind ? .north : .east }
            return .north
        }
        if right > 0 { return .west }
        if left > 0 { return .east }

        return switch ((facing - quarter / 2) & 4095) / quarter {
        case 1: .east
        case 2: .south
        case 3: .west
        default: .north
        }
    }

    /// The other side of the triangle to a point ``distance`` away. Nil if the first one is longer already.
    private static func leg(_ offset: Int) -> Int? {
        let square = (distance * distance << 12) - (offset * offset) >> 12
        return square < 0 ? nil : Int(Double(square << 12).squareRoot())
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
