import Foundation

/// The walk along which MAP0_S00 grows dark, from the two PAL tables of func_800DCDA8 and func_800DCF38.
package struct DarknessPath: Sendable {
    /// Original coordinates in Q12 metres, and how far the darkness has come there in Q12 percent.
    package struct Point: Equatable, Sendable {
        package let x, z, progress: Int
    }

    /// From the gate to the exit of the first room.
    package let alley: [Point]
    /// The first metre behind the second gate.
    package let courtyard: [Point]

    private static let alleyTable = (address: 0x800e_1858, count: 6)
    private static let courtyardTable = (address: 0x800e_18a0, count: 2)
    private static let pointSize = 12

    init(overlay: Data) throws {
        alley = try Self.points(Self.alleyTable, in: overlay)
        courtyard = try Self.points(Self.courtyardTable, in: overlay)
    }

    private static func points(_ table: (address: Int, count: Int), in overlay: Data) throws -> [Point] {
        let start = table.address - MapEvent.overlayBase
        try overlay.check(start, table.count * pointSize)
        let points = (0..<table.count).map { index in
            let p = start + index * pointSize
            return Point(x: Int(overlay.i32(p)), z: Int(overlay.i32(p + 4)), progress: Int(overlay.i32(p + 8)))
        }

        let progress = points.map(\.progress)
        guard progress.first == 0, zip(progress, progress.dropFirst()).allSatisfy({ $0 < $1 }) else {
            throw FormatError("Invalid darkness path.")
        }
        return points
    }
}
