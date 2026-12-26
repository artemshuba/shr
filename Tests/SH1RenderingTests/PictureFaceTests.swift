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
            stride(from: 0, to: plain.rgba.count, by: 4).filter { start in
                (0..<3).contains {
                    plain.rgba[plain.rgba.startIndex + start + $0] != covered.rgba[covered.rgba.startIndex + start + $0]
                }
            }.map { SIMD2($0 / 4 % plain.width, $0 / 4 / plain.width) })
        #expect(changed.count > 500)
        #expect(changed.allSatisfy { (160...224).contains($0.x) && $0.y >= plain.height / 2 - 1 })
    }
}
