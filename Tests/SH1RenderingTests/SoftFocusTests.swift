import CoreGraphics
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

@MainActor
struct SoftFocusTests {
    /// As many pixels as the original shows, so that a step is one of them.
    private static let width = 320, height = 255

    /// The four layers of func_800D0608 leave a quarter of each neighbour, less what the GPU rounds off.
    @Test(.needsDisc, .needsMetal) func picturesMixTheirNeighbours() async throws {
        let assets = try TestDisc.combatAssets()
        let world = World(map: try TestDisc.map(Location(MapName(3, 2))), combatAssets: assets, isPractice: false)
        let stage = try Stage { _ in }
        stage.install(world)
        try stage.setLighting(.original)
        func paint(isSoft: Bool) async throws -> [SIMD3<Int>] {
            stage.render(
                camera: world.camera, fov: world.fieldOfView(gameplay: world.defaultFOV), player: world.visiblePlayer,
                hero: assets.hero, combat: world.combat, objects: world.objects, isSoft: isSoft)
            let size = CGSize(width: Self.width, height: Self.height)
            let bytes = try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
            return stride(from: 0, to: bytes.count, by: 4).map { index in
                [Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2])]
            }
        }
        _ = try await paint(isSoft: false)
        let sharp = try await paint(isSoft: false)
        // The layer shows the picture before, and there is none yet.
        #expect(try await paint(isSoft: true) == sharp)
        let soft = try await paint(isSoft: true)

        let black = SIMD3<Double>(repeating: Double(ScreenShade.black(NightStreet.brightness)) * 255 / 31)
        let loss = SIMD3<Double>(repeating: 0.875 * 255 / 31)
        var error = 0.0, change = 0.0, count = 0.0
        for y in 1..<(Self.height - 1) {
            for x in 1..<(Self.width - 1) {
                let index = y * Self.width + x
                let sum = sharp[index - 1] &+ sharp[index + 1] &+ sharp[index - Self.width] &+ sharp[index + Self.width]
                let mean = SIMD3<Double>(sum) / 4, shown = SIMD3<Double>(soft[index])
                error += simd_length(shown - simd_max(mean - loss, simd_min(mean, black)))
                change += simd_length(shown - SIMD3<Double>(sharp[index]))
                count += 1
            }
        }
        #expect(error / count < 1 && change / count > 2, "\(error / count) \(change / count)")
    }
}
