import Foundation
import SH1Assets

/// Where Harry is on a paper map: func_80067914.
package struct PaperMapPlace: Equatable, Sendable {
    /// From the center of the map, in pixels of its width.
    package let point: SIMD2<Int>
    /// 4096 to a turn. Zero points up.
    package let yaw: Int

    /// Q12.
    private static let sector = 40 * 4096
    private static let quarter = 1024
    /// Q12 meters for a pixel of the schools, and of the hospitals along X. Along Z six pixels take 0.8 meters.
    private static let schoolPixel = 819, hospitalPixel = 0x222, hospitalRow = 3276, hospitalRows = 6

    /// - Parameters:
    ///   - page: The paper map that is open.
    ///   - current: The paper map of the place where Harry is.
    ///   - position: Q12 along X and Z of the original.
    ///   - heading: 4096 to a turn, on the axes of the original.
    init?(
        on page: Int, current: Int, in map: MapName, at position: SIMD2<Int>, heading: Int, tables: PaperMapTables
    ) {
        guard page == current, let page = PaperMap(rawValue: page) else { return nil }

        let sector = SIMD2(Self.sector(position.x), Self.sector(position.y))
        let found: (point: SIMD2<Int>, turn: Int)? =
            switch page {
            case .oldTown: Self.oldTown(map, position, sector)
            case .centralTown, .otherCentralTown: Self.centralTown(map, position, sector)
            case .resortTown: Self.resortTown(map, position, sector)
            case .schoolBasement, .schoolGround, .schoolUpper, .schoolRoof, .otherSchoolBasement, .otherSchoolGround,
                .otherSchoolUpper, .otherSchoolRoof:
                Self.school(tables.school, position, sector)
            case .hospitalBasement, .hospitalGround, .hospitalSecond, .hospitalThird:
                Self.hospital(tables.hospital, position, sector)
            case .otherHospitalBasement, .otherHospitalGround, .otherHospitalSecond, .otherHospitalThird:
                Self.hospital(tables.otherHospital, position, sector)
            case .sewer: (Self.meters(-position.y, -position.x, 0.5) &+ [0, 40], -Self.quarter)
            case .lowerSewer: (Self.meters(-position.y, -position.x, 0.5) &+ [-80, -140], -Self.quarter)
            case .otherSewer: (Self.meters(-position.x, position.y, 0.5) &+ [55, -80], 2 * Self.quarter)
            case .otherPlaces: nil
            }
        guard let found else { return nil }

        point = found.point
        yaw = (heading + found.turn) & 4095
    }

    /// The sector of a coordinate. The edge belongs to the one below.
    private static func sector(_ value: Int) -> Int { value <= 0 ? (value - sector) / sector : value / sector }

    /// Both values over a scale, rounded toward zero.
    private static func meters(_ x: Int, _ y: Int, _ scale: Double) -> SIMD2<Int> {
        let unit = Int(scale * 4096)
        return [x / unit, y / unit]
    }

    /// How far Harry is from the center of his sector.
    private static func offset(_ position: SIMD2<Int>, in place: SIMD2<Int>) -> SIMD2<Int> {
        [position.x - place.x * sector - sector / 2, position.y - place.y * sector - sector / 2]
    }

    // MARK: - Buildings

    private static func school(
        _ building: PaperMapTables.Building, _ position: SIMD2<Int>, _ sector: SIMD2<Int>
    ) -> (point: SIMD2<Int>, turn: Int)? {
        let offset = offset(position, in: sector)
        // One corridor lies the other way around.
        if sector == [-2, 0] {
            return building.center(of: sector).map {
                ($0 &+ [offset.x / -schoolPixel, offset.y / schoolPixel], 2 * quarter)
            }
        }
        return building.center(of: sector).map { ($0 &+ [offset.x / schoolPixel, offset.y / -schoolPixel], 0) }
    }

    private static func hospital(
        _ building: PaperMapTables.Building, _ position: SIMD2<Int>, _ sector: SIMD2<Int>
    ) -> (point: SIMD2<Int>, turn: Int)? {
        let offset = offset(position, in: sector)
        return building.center(of: sector).map {
            ($0 &+ [offset.x / hospitalPixel, offset.y * hospitalRows / -hospitalRow], 0)
        }
    }
}

// MARK: - Town

/// In the houses of the town Harry stands where their doors are.
extension PaperMapPlace {
    private static func oldTown(
        _ map: MapName, _ position: SIMD2<Int>, _ sector: SIMD2<Int>
    ) -> (point: SIMD2<Int>, turn: Int)? {
        switch (map.chapter, map.section) {
        case (2, 0): streetsOfOldTown(position, sector).map { ($0, 0) }
        case (0, 2):
            switch (sector.x, sector.y) {
            case (-3, 0): ([-103, 103], 0)
            case (-4, 0): ([36, -76], quarter)
            case (-5, 0): ([62, 50], 2 * quarter)
            case (-4, 1): ([-58, -28], 0)
            default: nil
            }
        case (2, 1): ([38, 50], 2 * quarter)
        case (0, 1): ([33, -28], 0)
        case (1, 6): ([-123, 81], -quarter)
        default: nil
        }
    }

    private static func streetsOfOldTown(_ position: SIMD2<Int>, _ sector: SIMD2<Int>) -> SIMD2<Int>? {
        switch (sector.x, sector.y) {
        case (-5, 9): [43, -34]
        case (-5, 7), (-3, 5), (-3, 6): [-11, -19]
        case (1, 9): [-63, 73]
        case (3, 9): [-63, -28]
        case (2, 7), (3, 7): [-58, 73]
        case (2, 5), (3, 5): [-58, -28]
        case (5, 5): [-112, 51]
        case (-2, 8), (5, 8): [116, 47]
        case (_, ..<4), (-1...0, 4...5): meters(position.x, -position.y, 2) &+ [19, 1]
        default: nil
        }
    }

    private static func centralTown(
        _ map: MapName, _ position: SIMD2<Int>, _ sector: SIMD2<Int>
    ) -> (point: SIMD2<Int>, turn: Int)? {
        switch (map.chapter, map.section) {
        case (2, 2), (4, 2), (4, 5):
            switch (sector.x, sector.y) {
            case (-6, 2): ([94, -103], 0)
            case (-3, 2), (-4, 2): ([-12, 63], 2 * quarter)
            case (3, -1): ([-16, 91], 0)
            // This part of the street lies elsewhere in the world.
            case (-3, 4), (-3, 5): (meters(position.x, 280 * 4096 - position.y, 1) &+ [80, 0], 0)
            default: (meters(position.x, -position.y, 1) &+ [80, 0], 0)
            }
        case (4, 1): ([95, -103], 0)
        case (4, 3):
            switch (sector.x, sector.y) {
            case (3, 1), (4, 1): ([100, -61], 0)
            case (2, -3), (3, -3): ([115, -61], 0)
            case (5, -1): ([115, -63], quarter)
            case (2, 3), (3, 3): ([125, -60], 0)
            default: nil
            }
        case (2, 4):
            switch (sector.x, sector.y) {
            case (-3, 1), (-1, 0): ([-19, -14], 0)
            case (-2, 0): ([-21, -14], 0)
            default: nil
            }
        default: nil
        }
    }

    private static func resortTown(
        _ map: MapName, _ position: SIMD2<Int>, _ sector: SIMD2<Int>
    ) -> (point: SIMD2<Int>, turn: Int)? {
        switch (map.chapter, map.section) {
        case (5, 1):
            // The motel lies elsewhere in the world.
            let isInMotel = sector.y == -1 && (sector.x == -4 || sector.x == -5)
            return (meters(position.x, -position.y, 2) &+ (isInMotel ? [147, -24] : [60, -85]), 0)
        case (5, 2):
            return switch (sector.x, sector.y) {
            case (3, 1): ([87, -56], quarter)
            case (3, 0): ([54, -53], quarter)
            default: nil
            }
        case (5, 3):
            return switch (sector.x, sector.y) {
            case (2, 1): ([69, -19], 0)
            case (2, 0): ([74, -12], -quarter)
            case (1, 0): ([74, -14], 0)
            case (1, 1): ([73, -14], 0)
            default: nil
            }
        case (6, 0): return (meters(position.x, -position.y, 2) &+ [0, 55], 0)
        case (6, 1): return ([-77, sector == [-2, 1] ? 43 : 46], 0)
        case (6, 2): return ([-55, 84], sector == [1, -1] ? 0 : quarter)
        default: return nil
        }
    }
}
