import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Rendering

/// The optional lighting against the original picture of the same frame.
@Test(.needsDisc, .needsMetal)
@MainActor func dynamicLightingShadesTheStreet() async throws {
    let disc = try TestDisc.library()
    let resources = try CombatAssets(disc)
    let map = try disc.map(.opening, loadStory: false)
    let street = LitScene(
        stage: try Stage { _ in }, world: World(map: map, combatAssets: resources), hero: resources.hero)
    try #require(street.stage.supportsDynamicLighting)

    // The two shaders round a few pixels differently.
    let rounding = 0.01

    // Standing: the shadow darkens some of the picture, and nothing lights up the open road.
    let original = try await street.picture(.original)
    let shaded = try await street.picture(.dynamic)
    #expect(abs(shaded.road - original.road) < rounding)
    #expect(shaded.darkerPixels(than: original) > 100)
    #expect(try await street.picture(.original).pixels == original.pixels)

    // Hard edges leave fewer half-dark pixels between the light and the shadow. Soft ones come back unchanged.
    street.stage.setShadows(.hard)
    let hard = try await street.picture(.dynamic)
    #expect(abs(hard.road - original.road) < rounding)
    #expect(hard.darkerPixels(than: original) > 100)
    #expect(hard.shadowEdge(from: original) < shaded.shadowEdge(from: original) * 0.8)
    street.stage.setShadows(.soft)
    #expect(try await street.picture(.dynamic).pixels == shaded.pixels)

    // Firing: the flash reaches the road, only with dynamic lighting and only while it is drawn.
    try street.fire()
    let before = try await street.picture(.original)
    let lit = try await street.picture(.dynamic)
    #expect(before.road == original.road)
    #expect(lit.road > before.road + 2)
    street.settle()
    #expect(try await abs(street.picture(.dynamic).road - original.road) < rounding)

    // A new location starts over, and without the combat test there is nothing to switch.
    street.stage.install(World(map: map))
    #expect(!street.stage.supportsDynamicLighting)
    #expect(throws: LitStreet.LightingError.self) { try street.stage.setLighting(.dynamic) }
}

private struct Picture {
    static let width = 560, height = 315
    static let size = CGSize(width: width, height: height)
    /// Open road right of Harry, clear of his shadow and the lamp's.
    private static let roadColumns = 420..<540, roadRows = 250..<310

    let pixels: [UInt8]

    /// The mean 8-bit value of the open road.
    var road: Double {
        var sum = 0
        for y in Self.roadRows {
            for x in Self.roadColumns { sum += brightness(y * Self.width + x) }
        }
        return Double(sum) / Double(3 * Self.roadRows.count * Self.roadColumns.count)
    }

    func darkerPixels(than other: Picture) -> Int {
        /// Summed over the three channels, clear of rounding.
        let visibleStep = 24
        return (0..<Self.width * Self.height).filter { brightness($0) < other.brightness($0) - visibleStep }.count
    }

    /// The share of the pixels shaded at all that are only slightly darker than in `other`, around Harry's feet.
    func shadowEdge(from other: Picture) -> Double {
        /// The ground between Harry and the open road.
        let columns = 300..<370, rows = 230..<260
        var slight = 0, shaded = 0
        for y in rows {
            for x in columns {
                let before = Double(other.brightness(y * Self.width + x))
                let loss = 1 - Double(brightness(y * Self.width + x)) / max(1, before)
                if loss > 0.03 { shaded += 1 }
                if loss > 0.03 && loss < 0.25 { slight += 1 }
            }
        }
        return Double(slight) / Double(max(1, shaded))
    }

    private func brightness(_ pixel: Int) -> Int { pixels[pixel * 4..<pixel * 4 + 3].reduce(0) { $0 + Int($1) } }
}

/// The combat test's street with Harry in view from the side.
@MainActor private final class LitScene {
    let stage: Stage
    private var world: World
    private let hero: CharacterModel
    private let camera: CameraPose

    init(stage: Stage, world: World, hero: CharacterModel) {
        self.stage = stage
        self.world = world
        self.hero = hero
        var camera = world.camera
        if let player = world.visiblePlayer {
            camera.position = player.position + [2.6, 1.7, 1.6]
            camera.yaw = -.pi * 0.32
            camera.pitch = 0.22
        }
        self.camera = camera
        stage.install(world)
    }

    func fire() throws {
        world.combatKey(.attack, down: true)
        for _ in 0..<240 where world.combat?.effects.flash == nil { tick() }
        world.combatKey(.attack, down: false)
        let flash = try #require(world.combat?.effects.flash)
        #expect(flash.brightness > 0 && flash.brightness <= 1)
        #expect(simd_distance(flash.center, flash.muzzle) < 0.3)
    }

    /// Lets the flash end.
    func settle() {
        for _ in 0..<12 { tick() }
    }

    func picture(_ mode: LightingMode) async throws -> Picture {
        try draw(mode)
        let image = try #require(await stage.output.renderImage(size: Picture.size, shaderTime: 0))
        return Picture(pixels: image.rgba8Pixels)
    }

    private func draw(_ mode: LightingMode) throws {
        try stage.setLighting(mode)
        stage.render(
            camera: camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: hero, combat: world.combat)
    }

    private func tick() { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
}
