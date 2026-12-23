import AtomicBase
import Foundation
import SH1Assets
import SHCore
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

struct RoadPicture {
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

    private func brightness(_ pixel: Int) -> Int { pixels[pixel * 4..<pixel * 4 + 3].reduce(0) { $0 + Int($1) } }
}

/// The combat test's street with Harry in view from the side.
@MainActor final class RoadScene {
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

    func picture(_ mode: LightingMode) async throws -> RoadPicture {
        try draw(mode)
        let image = try #require(await stage.output.renderImage(size: RoadPicture.size, shaderTime: 0))
        return RoadPicture(pixels: image.rgba8Pixels)
    }

    private func draw(_ mode: LightingMode) throws {
        try stage.setLighting(mode)
        stage.render(
            camera: camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: hero, combat: world.combat)
    }

    private func tick() { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
}
