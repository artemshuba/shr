import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// The moving parts of the ending on the lighthouse, func_800D0500 of MAP6_S02.
@Suite(.needsDisc) @MainActor
struct PictureFaceTests {
    /// The numbers of the files with the ship and with the parts that move over it.
    private static let background = 2034, parts = 2038

    /// A face changes the picture where it lies, and nowhere else.
    @Test func faceLiesOverThePicture() throws {
        let map = try TestDisc.map(.lighthouse), painter = ScenePainter(try #require(map.story), assets: map.menus)
        let corners = [SIMD2(0, 0), [64, 0], [0, 64], [64, 64]].map { corner in
            PictureFace.Corner(point: corner, texel: corner)
        }
        var picture = StoryPicture(.file(Self.background))
        let plain = try #require(painter.picture(of: picture, isFine: false))
        picture.faces = [PictureFace(file: Self.parts, light: SIMD3(repeating: 128), corners: corners)]
        let covered = try #require(painter.picture(of: picture, isFine: false))
        #expect(covered.width == plain.width && covered.height == plain.height)

        let changed = Set(
            Self.differences(plain, covered).map { SIMD2($0 / 4 % plain.width, $0 / 4 / plain.width) })
        #expect(changed.count > 500)
        #expect(changed.allSatisfy { (160...224).contains($0.x) && $0.y >= plain.height / 2 - 1 })
    }

    /// The sprites of a panel cover the picture or mix with it, and colors come from the palette that they name.
    @Test func faceMixesWithThePicture() throws {
        let map = try TestDisc.map(.lighthouse), painter = ScenePainter(try #require(map.story), assets: map.menus)
        let corners = [SIMD2(0, 0), [64, 0], [0, 64], [64, 64]].map { corner in
            PictureFace.Corner(point: corner, texel: corner)
        }
        func sum(_ blend: PictureFace.Blend?) throws -> Int {
            var picture = StoryPicture(.file(Self.background))
            picture.faces =
                blend.map {
                    [PictureFace(file: Self.parts, light: SIMD3(repeating: 128), blend: $0, corners: corners)]
                } ?? []
            return try #require(painter.picture(of: picture, isFine: false)).rgba.reduce(0) { $0 + Int($1) }
        }
        let plain = try sum(nil), covered = try sum(.covers)
        let between = min(plain, covered)...max(plain, covered)
        #expect(try sum(.adds) > plain && sum(.subtracts) < plain)
        #expect(try between.contains(sum(.averages)))
    }

    /// 3X3DOR.TIM and HS_PANEL.TIM hold more than the screen shows: Screen_BackgroundImgDraw takes 320 columns.
    @Test(arguments: [(1788, 336), (1866, 334)]) func screenHasItsWidth(file: Int, width: Int) throws {
        let story = try #require(try TestDisc.map(Location(MapName(7, 1))).story)
        let picture = try #require(story.picture(file)), screen = try #require(story.screen(file))
        #expect(picture.width == width && screen.width == 320 && screen.height == picture.height)

        let second = Array(picture.rgba.dropFirst(4 * width).prefix(4 * 320))
        #expect(Array(screen.rgba.dropFirst(4 * 320).prefix(4 * 320)) == second)
    }

    /// The first bytes of the pixels that differ.
    private static func differences(_ plain: MenuPainter.Picture, _ covered: MenuPainter.Picture) -> [Int] {
        stride(from: 0, to: plain.rgba.count, by: 4).filter { start in
            (0..<3).contains {
                plain.rgba[plain.rgba.startIndex + start + $0] != covered.rgba[covered.rgba.startIndex + start + $0]
            }
        }
    }
}
