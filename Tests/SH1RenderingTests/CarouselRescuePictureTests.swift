import AtomicBase
import CoreGraphics
import SH1Assets
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

/// The scene in which Harry saves Cybil, in both looks.
@Suite(.needsDisc)
struct CarouselRescuePictureTests {
    private static let size = CGSize(width: 320, height: 240)

    /// A picture of the scene and what it shows only for this test.
    @MainActor private struct Show {
        var world: World
        let stage: Stage
        let hero: CharacterModel

        init(isEnhanced: Bool) throws {
            let assets = try TestDisc.combatAssets()
            world = World(
                map: try TestDisc.map(.carousel, loadStory: false), combatAssets: assets,
                rules: CombatRules(difficulty: .normal, opponents: .monsterCybil))
            stage = try Stage { _ in }
            hero = assets.hero
            stage.install(world)
            if isEnhanced { try stage.setLighting(.enhanced) }
            advance(30)
            world.events.setFlag(CarouselFlag.isTreated)
        }

        mutating func advance(_ ticks: Int) {
            for _ in 0..<ticks { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
        }

        /// - Parameters:
        ///   - thing: What Harry has in his hand, or nothing.
        ///   - tint: What the picture loses.
        func pixels(thing: CharacterModel?, tint: SIMD3<Int>) async throws -> [UInt8] {
            for _ in 0..<2 {
                stage.render(
                    camera: world.camera, fov: world.fieldOfView(gameplay: world.defaultFOV),
                    player: world.visiblePlayer, hero: hero, sceneTime: 0, combat: world.combat, prop: thing,
                    parts: world.parts, moving: world.movingParts, hidesHarry: world.hidesHarry, tint: tint)
                _ = await stage.output.renderImage(size: CarouselRescuePictureTests.size, shaderTime: 0)
            }
            let image = await stage.output.renderImage(size: CarouselRescuePictureTests.size, shaderTime: 0)
            return try #require(image).rgba8Pixels
        }

        func pixels() async throws -> [UInt8] { try await pixels(thing: world.sceneItem, tint: world.tint) }
    }

    private static func sum(_ pixels: [UInt8], channel: Int) -> Int {
        stride(from: channel, to: pixels.count, by: 4).reduce(0) { $0 + Int(pixels[$1]) }
    }

    private static func changes(_ first: [UInt8], _ second: [UInt8]) -> Int {
        zip(first, second).count { abs(Int($0) - Int($1)) > 8 }
    }

    @Test(.needsMetal, arguments: [false, true]) @MainActor func bottleSmokeAndParasiteShow(isEnhanced: Bool)
        async throws
    {
        var show = try Show(isEnhanced: isEnhanced)
        show.advance(20)
        #expect(show.world.sceneItem != nil)
        let armed = try await show.pixels(), empty = try await show.pixels(thing: nil, tint: .zero)
        #expect(Self.changes(armed, empty) > 60)

        // The parasite lies next to Cybil, in its smoke.
        show.advance(1720 - 20)
        let parasite = show.world.combat?.enemies.firstIndex { $0 is Parasite }
        #expect(parasite != nil && show.world.combat?.effects.fumes.isEmpty == false)
        let whole = try await show.pixels()
        show.world.encounter?.scene.affect { $0.effects.fumes = [] }
        let clear = try await show.pixels()
        #expect(Self.changes(whole, clear) > 60)
        show.world.encounter?.scene.put(AbsentEnemy(), in: try #require(parasite))
        let floor = try await show.pixels()
        #expect(Self.changes(clear, floor) > 60)
    }

    /// `func_800E74C4` takes the blue away, but the original's brightness screen comes after it and stays grey.
    @Test(.needsMetal, arguments: [false, true]) @MainActor func talkHasATint(isEnhanced: Bool) async throws {
        var show = try Show(isEnhanced: isEnhanced)
        show.advance(120 * 45)
        #expect(show.world.tint == [0, 1, 6] && show.world.hidesHarry)
        let tinted = try await show.pixels(), plain = try await show.pixels(thing: nil, tint: .zero)
        #expect(Self.sum(tinted, channel: 2) < Self.sum(plain, channel: 2))
        #expect(Self.sum(tinted, channel: 0) == Self.sum(plain, channel: 0))
        // Above the tent.
        let corner = Array(tinted[0..<3])
        #expect(isEnhanced ? corner.allSatisfy { $0 <= 1 } : corner == [25, 25, 25], "\(corner)")
    }
}
