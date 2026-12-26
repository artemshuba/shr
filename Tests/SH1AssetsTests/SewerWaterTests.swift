import SH1TestSupport
import Testing
import simd
@testable import SH1Assets

/// The water of the sewers, MAP5_S00 and MAP6_S03.
@Suite(.needsDisc)
struct SewerWaterTests {
    private static let sewer = Location(MapName(5, 0)), lowerSewer = Location(MapName(6, 3))

    /// WATER_LIGHT_ZONES_0 and WATER_LIGHT_ZONES_1 in map_info.c. The upper ends lie outside.
    @Test func lampShinesOnlyOverTheWater() throws {
        func zones(_ location: Location, at x: Float, _ z: Float) throws -> [Int] {
            let zones = try #require(try TestDisc.map(location).water).zones
            #expect(zones.allSatisfy { $0.height == -0.5 })
            return zones.indices.filter { zones[$0].contains([x, 1, -z]) }
        }

        #expect(try zones(Self.sewer, at: -120, -120) == [0])
        #expect(try zones(Self.sewer, at: 79, 39) == [0])
        #expect(try zones(Self.sewer, at: 39, 39) == [0, 1])
        #expect(try zones(Self.sewer, at: 39, 79) == [1])
        #expect(try zones(Self.sewer, at: 40, 40).isEmpty)
        #expect(try zones(Self.lowerSewer, at: -160, 159) == [0])
        #expect(try zones(Self.lowerSewer, at: 159, -160) == [1])
        #expect(try zones(Self.lowerSewer, at: 40, 40).isEmpty)
    }

    /// The faces of the water name texels of a tile of 32 by 32, and they lie flat.
    @Test(arguments: [sewer, lowerSewer])
    func waterHasFacesOfItsOwn(location: Location) throws {
        let water = try #require(try TestDisc.map(location).water)
        #expect(!water.corners.isEmpty && water.corners.count.isMultiple(of: 3))
        let side = Float(WaterSheet.side)
        #expect(water.corners.allSatisfy { (0...side).contains($0.texel.x) && (0...side).contains($0.texel.y) })
    }

    @Test func noOtherMapHasSuchWater() throws {
        #expect(try TestDisc.map(Location(MapName(5, 1))).water == nil)
        #expect(try TestDisc.map(.town).water == nil)
    }

    /// func_8008E5B4 begins anew after 128 pictures, and the waves move from each second picture to the next.
    @Test func wavesMoveOverEachOther() throws {
        let sheet = try #require(try TestDisc.map(Self.sewer).water).sheet
        #expect(sheet.rgba.count == WaterSheet.width * WaterSheet.height * 4)

        func tile(_ step: Int) -> [UInt8] {
            let corner = WaterSheet.corner(of: step)
            return (0..<WaterSheet.side).flatMap { line in
                let start = ((corner.y + line) * WaterSheet.width + corner.x) * 4
                return sheet.rgba[start..<start + WaterSheet.side * 4]
            }
        }
        let first = tile(0)
        #expect(Set(first).count > 4)
        #expect(tile(2) != first && tile(WaterSheet.steps / 2) != first)
        #expect(WaterSheet.reflectionCorner.y + WaterSheet.reflection.y == WaterSheet.height)
    }
}
