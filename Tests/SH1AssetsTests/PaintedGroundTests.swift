import Foundation
import SH1TestSupport
import Testing
import simd
@testable import SH1Assets

/// The pictures that the lighthouse and the resort area lay over their ground, MAP6_S02 and MAP6_S00.
struct PaintedGroundTests {
    /// func_800D1EB8 gives each texel the mean of its neighbours, rounded up, and takes nothing from outside.
    @Test func lightSpreadsToTheTexelsAround() throws {
        var texels = [UInt8](repeating: 0, count: 16)
        texels[5] = 15
        var picture = try IndexedPicture(Self.tim(width: 4, texels: texels))
        #expect(picture.width == 4 && picture.height == 4 && picture.palettes == 1)

        picture.spread()
        // 15 / 8, rounded up. The one in the middle has only dark neighbours.
        #expect(picture.indices == [2, 2, 2, 0, 2, 0, 2, 0, 2, 2, 2, 0, 0, 0, 0, 0])
        picture.spread()
        // Two neighbours in the corner, eight around the middle.
        #expect(picture.indices[0] == 1 && picture.indices[5] == 2 && picture.indices[15] == 1)
    }

    @Test func firstColorOfAPaletteIsAHole() throws {
        let picture = try IndexedPicture(Self.tim(width: 4, texels: [0, 1, 2, 3]))
        let row = picture.painted(columns: 0..<4, palette: 0)
        #expect(row.count == 16 && row[3] == 0 && row[7] == 255)
        #expect(Array(picture.painted(columns: 2..<3, palette: 0)) == Array(row[8..<12]))
    }

    /// A TIM with 4 bits to a texel and gray colors.
    private static func tim(width: Int, texels: [UInt8]) -> Data {
        func halves(_ values: [Int]) -> [UInt8] {
            values.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] }
        }

        let colors = (0..<16).map { $0 | $0 << 5 | $0 << 10 }
        let pixels = stride(from: 0, to: texels.count, by: 2).map { texels[$0] | texels[$0 + 1] << 4 }
        var bytes = halves([16, 0, 8, 0])
        bytes += halves([12 + colors.count * 2, 0, 0, 0, colors.count, 1]) + halves(colors)
        bytes += halves([12 + pixels.count, 0, 0, 0, width / 4, texels.count / width]) + pixels
        return Data(bytes)
    }
}

/// The same with the pictures of the disc.
@Suite(.needsDisc)
struct PaintedGroundDiscTests {
    @Test func onlyTwoMapsPaintTheirGround() throws {
        let library = try TestDisc.library()
        for name in MapName.all {
            let code = try MapCode(
                overlay: library.file(name.file), program: library.program, executable: library.executable, map: name)
            let look = [.otherResort: PaintedGround.Look.changing, .lighthouse: .light][Location(name)]
            #expect(code.ground == look, "\(name.file)")
            #expect((try PaintedGroundSheet(code.ground, library: library) == nil) == (look == nil))
        }
    }

    /// Each layer of the light covers more than the one below it.
    @Test func layersOfTheLightSpread() throws {
        let sheet = try #require(try PaintedGroundSheet(.light, library: TestDisc.library()))
        let side = PaintedGroundSheet.side, layer = side * side * 4
        #expect(sheet.height == side * PaintedGroundSheet.lightLayers && sheet.rgba.count == sheet.height * side * 4)

        let covered = (0..<PaintedGroundSheet.lightLayers).map { index in
            stride(from: index * layer + 3, to: (index + 1) * layer, by: 4).count { sheet.rgba[$0] > 0 }
        }
        #expect(covered[0] > 0 && zip(covered, covered.dropFirst()).allSatisfy { $0 < $1 }, "\(covered)")
    }

    @Test func groundOfTheResortHasFiveStages() throws {
        let sheet = try #require(try PaintedGroundSheet(.changing, library: TestDisc.library()))
        #expect(sheet.height == PaintedGroundSheet.side * 5)
        let page = sheet.rgba.count / 5
        #expect(Set((0..<5).map { Array(sheet.rgba[$0 * page..<($0 + 1) * page]) }).count == 5)
    }

    /// The sign on the lighthouse and the lights of the resort add their texture to the picture.
    @Test func partsOfTheMapShineByThemselves() throws {
        #expect(try !TestDisc.map(.lighthouse).glows.isEmpty)
        let resort = try TestDisc.map(.otherResort)
        #expect(!resort.glows.isEmpty && resort.glows.allSatisfy { $0.place != nil && !$0.batches.isEmpty })
        #expect(try TestDisc.map(.otherSewer).glows.isEmpty)
    }
}
