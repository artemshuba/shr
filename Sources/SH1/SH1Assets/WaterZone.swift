import Foundation
import simd

/// A part of an area with water on which the flashlight shines, `s_WaterZone`.
package struct WaterZone: Sendable {
    private static let size = 12
    /// `s_MapInfo.waterZones`
    private static let pointer = 8
    /// More than any area has.
    private static let limit = 64
    private static let unitsPerMetre: Float = 16

    /// The height of the water, in metres up.
    package let height: Float
    /// Where the lamp has to be, in metres on the axes of the disc. The upper ends lie outside.
    private let x, z: Range<Float>

    /// - Parameter row: The offset of the area in MAP_INFOS.
    static func all(row: Int, in program: GameProgram) throws -> [Self] {
        let data = program.data
        try data.check(row + pointer, 4)
        let address = data.u32(row + pointer)
        guard address != 0 else { return [] }

        var zones = [Self]()
        let start = program.offset(of: address)
        for zone in (0..<limit).lazy.map({ start + $0 * size }) {
            try data.check(zone, size)
            guard data.u8(zone) != 0 else { break }

            let fields = (1...5).map { Float(data.i16(zone + $0 * 2)) / unitsPerMetre }
            guard fields[1] <= fields[2], fields[3] <= fields[4] else { throw FormatError("Unknown water zone.") }

            zones.append(Self(height: -fields[0], x: fields[1]..<fields[2], z: fields[3]..<fields[4]))
        }
        return zones
    }

    /// LensFlare_WaterZoneGet.
    ///
    /// - Parameter lamp: Metres on the axes of the renderer.
    package func contains(_ lamp: SIMD3<Float>) -> Bool { x.contains(lamp.x) && z.contains(-lamp.z) }
}
