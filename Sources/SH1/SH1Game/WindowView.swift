import SH1Assets
import simd

/// The street behind the windows of a room, which is a part of the same sector.
///
/// Only two rooms have any: the bus and the store of MAP0_S02. Behind the windows of all other rooms is nothing.
package struct WindowView: Sendable {
    /// The sectors of the two along X and Z of the original, and the numbers of their rooms.
    private static let rooms = [SIMD2<Int>(-3, 0): 2, SIMD2<Int>(-4, 0): 3]

    /// Hides the snow from the room. See ``SnowWalls``.
    private let walls: [SnowWall]

    /// - Parameter sector: See ``MapArea/sector(at:)``.
    package init?(from sector: SIMD2<Int>, of location: Location) {
        guard location == .townHouses, let room = Self.rooms[sector], let walls = SnowWalls.houseWalls(room) else {
            return nil
        }

        self.walls = walls
    }

    /// Splits triangles by the side of the windows where they are. One that crosses them belongs to the room.
    package func split(_ corners: [MapScene.Corner]) -> (inside: [MapScene.Corner], outside: [MapScene.Corner]) {
        var inside = [MapScene.Corner](), outside = inside
        for start in stride(from: 0, to: corners.count, by: 3) {
            let triangle = corners[start..<min(start + 3, corners.count)]
            if triangle.contains(where: { isInside($0.position) }) {
                inside += triangle
            } else {
                outside += triangle
            }
        }
        return (inside, outside)
    }

    /// - Parameter point: On the axes of the renderer, in metres.
    private func isInside(_ point: SIMD3<Float>) -> Bool {
        let place = SIMD2<Int>(SIMD2(point.x, -point.z) * 4096)
        return walls.allSatisfy { $0.hides(place) }
    }
}
