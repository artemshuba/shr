import AtomicBase
import CoreGraphics
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

// Regressions of the pictures of the last scene, not evidence of fidelity.

/// The light over the child is behind the camera while Harry holds the baby, and lights him in both looks.
@Test(.needsDisc, .needsMetal, arguments: [LightingMode.original, .enhanced])
@MainActor func haloBehindTheEyeLightsTheScene(_ mode: LightingMode) async throws {
    let assets = try TestDisc.combatAssets()
    var world = World(
        map: try TestDisc.map(.nowhere, loadStory: false), combatAssets: assets,
        rules: CombatRules(opponents: .incubus))
    for _ in 0..<(120 * 60) where !world.inCutscene {
        world.encounter?.scene.direct(Incubus.self) { $0.hit(600 * 4096) }
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }
    /// Whether nothing of the light is in front of the camera.
    var isBehind: Bool {
        guard let halo = world.combat?.halo, !halo.isEmpty else { return false }

        let view = CameraView(world.camera)
        return halo.allSatisfy { simd_dot($0.near - view.eye, view.forward) < 0 }
    }
    for _ in 0..<(120 * 95) where !isBehind {
        world.advance(seconds: 1.0 / 120, controls: [], running: false)
    }
    let combat = try #require(world.combat)
    #expect(world.isStaged && isBehind)

    let stage = try Stage { _ in }
    stage.install(world)
    try stage.setLighting(mode)
    func light(_ combat: CombatScene) async throws -> Int {
        stage.render(
            camera: world.camera, fov: world.fieldOfView(gameplay: world.defaultFOV), player: world.visiblePlayer,
            hero: assets.hero, sceneTime: 0, combat: combat, figures: world.figures, moving: world.movingParts)
        let picture = try #require(
            await stage.output.renderImage(size: CGSize(width: 160, height: 120), shaderTime: 0))
        return picture.rgba8Pixels.reduce(0) { $0 + Int($1) }
    }
    _ = try await light(combat)
    let lit = try await light(combat)
    var dark = combat
    dark.halo = []
    let unlit = try await light(dark)
    // The lamps of Enhanced alone add a few hundredths.
    #expect(Double(lit) > 1.4 * Double(unlit), "\(lit) \(unlit)")
}

/// The story up to a picture that the functions of the last room draw something on.
private func story(flags: Set<Int>, until isDone: (World) -> Bool) throws -> World {
    var condition = StoryCondition()
    condition.isFlashlightOn = true
    let arrival = StorySave(
        flags: flags, position: [139.7, 101.1], yaw: 0, belongings: Belongings(), condition: condition)
    var world = World(
        map: try TestDisc.map(.nowhere), combatAssets: try TestDisc.combatAssets(), isPractice: false,
        arrival: arrival)
    for picture in 0..<(30 * 400) where !isDone(world) {
        if world.script != nil && picture.isMultiple(of: 4) { world.interact() }
        world.advance(seconds: 1.0 / 30, controls: [], running: false)
    }
    return world
}

@MainActor private struct StoryPainter {
    static let size = CGSize(width: 320, height: 256)
    let stage: Stage

    init(_ world: World) throws {
        stage = try Stage { _ in }
        stage.install(world)
    }

    /// Red, green and blue of every pixel, from 0 to 255.
    func paint(
        _ world: World, combat: CombatScene?, afterimage: Afterimage? = nil, blackness: Float = 0, time: Double = 0
    ) async throws -> [SIMD3<Int>] {
        stage.render(
            camera: world.camera, fov: world.fieldOfView(gameplay: world.defaultFOV), player: world.visiblePlayer,
            hero: try TestDisc.combatAssets().hero, sceneTime: time, combat: combat, figures: world.figures,
            moving: world.movingParts, hidesHarry: world.hidesHarry, afterimage: afterimage,
            blackness: blackness)
        let image = try #require(await stage.output.renderImage(size: Self.size, shaderTime: 0)).rgba8Pixels
        return stride(from: 0, to: image.count, by: 4).map { index in
            [Int(image[index]), Int(image[index + 1]), Int(image[index + 2])]
        }
    }
}

/// The light on a grid lies around its place in the room, also while the camera looks down.
@Test(.needsDisc, .needsMetal, arguments: [(449, LightningPicture.Wave.Look.beam), (391, .splash)])
@MainActor func lightOnAGridLiesAroundItsPlace(flag: Int, look: LightningPicture.Wave.Look) async throws {
    func wave(_ world: World) -> LightningPicture.Wave? {
        world.combat?.lightning?.waves.first { $0.look == look && $0.grid.reduce(0) { $0 + Int($1) } > 6000 }
    }
    let world = try story(flags: [flag]) { wave($0) != nil }
    let combat = try #require(world.combat), shown = try #require(wave(world))
    let painter = try StoryPainter(world)
    _ = try await painter.paint(world, combat: combat)
    let lit = try await painter.paint(world, combat: combat)
    var dark = combat
    dark.staged = nil
    let unlit = try await painter.paint(world, combat: dark)

    var light = SIMD2<Double>.zero, sum = 0.0
    let width = Int(StoryPainter.size.width)
    for (index, pair) in zip(lit, unlit).enumerated() {
        let gain = Double(max(0, (pair.0 &- pair.1).max()))
        light += SIMD2(Double(index % width), Double(index / width)) * gain
        sum += gain
    }
    #expect(sum > 1000)

    // The middle of the light on the grid itself.
    var middle = SIMD2<Double>.zero, weight = 0.0
    for (index, level) in shown.grid.enumerated() {
        middle += SIMD2(Double(index % shown.columns), Double(index / shown.columns)) * Double(level)
        weight += Double(level)
    }
    let offset = SIMD2<Double>(shown.corner) + middle / weight * SIMD2<Double>(shown.cell)
    let place = PALCamera.project(shown.place, from: world.camera, projection: world.visit?.projection ?? 240)
    // The picture shows 255 lines.
    let scale = StoryPainter.size.height / 255
    let expected = (SIMD2<Double>(place) + offset) * scale + SIMD2(160, 128)
    #expect(simd_distance(light / sum, expected) < 8, "\(light / sum) \(expected)")
}

/// The last picture stands still once, and then half of it stays in the new one.
@Test(.needsDisc, .needsMetal) @MainActor func halfOfTheLastPictureStays() async throws {
    let first = try story(flags: [449]) { $0.afterimage == .holds }
    let second = try story(flags: [449]) { world in
        world.afterimage == .blends && world.sceneTime > first.sceneTime + 0.3
    }
    let painter = try StoryPainter(first)
    _ = try await painter.paint(first, combat: first.combat)
    let old = try await painter.paint(first, combat: first.combat)
    let new = try await painter.paint(second, combat: second.combat)
    let recorded = try await painter.paint(first, combat: first.combat, afterimage: .records, time: 1)
    let held = try await painter.paint(second, combat: second.combat, afterimage: .holds, time: 1.04)
    let blended = try await painter.paint(second, combat: second.combat, afterimage: .blends, time: 1.08)
    let next = try await painter.paint(second, combat: second.combat, afterimage: .blends, time: 1.12)

    /// - Parameter mixes: How often the chip has mixed two pictures, which costs a quarter of a step of 31 each time and
    ///   half of what the last picture has lost.
    func error(_ picture: [SIMD3<Int>], share: Double, mixes: Int = 0) -> Double {
        let loss = (0..<mixes).reduce(0.0) { last, _ in last / 2 + 0.25 * 255 / 31 }
        let darkest = SIMD3<Double>(repeating: Double(old.map { $0.min() }.min() ?? 0))
        let sum = picture.indices.reduce(0.0) { sum, index in
            let mean = SIMD3<Double>(old[index]) * share + SIMD3<Double>(new[index]) * (1 - share)
            let expected = simd_max(mean - loss, simd_min(mean, darkest))
            return sum + simd_length(SIMD3<Double>(picture[index]) - expected)
        }
        return sum / Double(picture.count)
    }
    #expect(error(old, share: 0) > 4)
    #expect(error(recorded, share: 1) < 1 && error(held, share: 1) < 1)
    #expect(error(blended, share: 0.5, mixes: 1) < 1 && error(next, share: 0.25, mixes: 2) < 1)
}

/// func_800DE1FC keeps a picture, and later lays a share of it over the new ones, which mix with the last one as well.
@Test(.needsDisc, .needsMetal) @MainActor func theKeptPictureCoversTheNewOne() async throws {
    let first = try story(flags: [449]) { $0.afterimage == .holds }
    let second = try story(flags: [449]) { world in
        world.afterimage == .blends && world.sceneTime > first.sceneTime + 0.3
    }
    let painter = try StoryPainter(first)
    func paint(_ world: World, _ afterimage: Afterimage?, _ time: Double) async throws -> [SIMD3<Int>] {
        try await painter.paint(world, combat: world.combat, afterimage: afterimage, time: time)
    }
    _ = try await paint(first, nil, 0)
    let old = try await paint(first, nil, 0), new = try await paint(second, nil, 0)

    let kept = try await paint(first, .keeps, 1), held = try await paint(second, .holds, 1.04)
    // The last picture is the old one, and the new one is still covered.
    let covered = try await paint(second, .dissolves(1), 1.08)
    let half = try await paint(second, .dissolves(0.5), 1.12), clear = try await paint(second, .dissolves(0), 1.16)

    /// - Parameter mixes: How often the chip has mixed two pictures, which costs a quarter of a step of 31 each time and
    ///   half of what the last picture has lost.
    func error(_ picture: [SIMD3<Int>], share: Double, mixes: Int = 0) -> Double {
        let loss = (0..<mixes).reduce(0.0) { last, _ in last / 2 + 0.25 * 255 / 31 }
        let darkest = SIMD3<Double>(repeating: Double(old.map { $0.min() }.min() ?? 0))
        let sum = picture.indices.reduce(0.0) { sum, index in
            let mean = SIMD3<Double>(old[index]) * share + SIMD3<Double>(new[index]) * (1 - share)
            let expected = simd_max(mean - loss, simd_min(mean, darkest))
            return sum + simd_length(SIMD3<Double>(picture[index]) - expected)
        }
        return sum / Double(picture.count)
    }
    #expect(error(old, share: 0) > 4)
    #expect(error(kept, share: 1) < 1 && error(held, share: 1) < 1 && error(covered, share: 1, mixes: 1) < 1)
    #expect(error(half, share: 0.75, mixes: 2) < 1 && error(clear, share: 0.375, mixes: 3) < 1)
}

/// The chip drops the rest when it halves the sum of two pictures. What stands still gets half a step of 31 darker, but
/// never the brightness screen itself.
@Test(.needsDisc, .needsMetal) @MainActor func theTrailLosesHalfAStep() async throws {
    let world = try story(flags: [449]) { $0.afterimage == .holds }
    let painter = try StoryPainter(world)
    _ = try await painter.paint(world, combat: world.combat)
    let plain = try await painter.paint(world, combat: world.combat)
    var last = plain
    for (index, afterimage) in ([.records, .holds] + [Afterimage](repeating: .blends, count: 8)).enumerated() {
        last = try await painter.paint(
            world, combat: world.combat, afterimage: afterimage, time: 1 + 0.04 * Double(index))
    }

    let step = 255.0 / 31, bright = plain.indices.filter { plain[$0].min() > 80 }
    let losses = bright.map { Double((plain[$0] &- last[$0]).wrappedSum()) / 3 }
    let loss = losses.reduce(0, +) / Double(losses.count)
    #expect(bright.count > 200 && abs(loss - step / 2) < 1, "\(loss)")
    let darkest = plain.map { $0.min() }.min() ?? 0
    #expect(last.allSatisfy { $0.min() >= darkest - 1 })
}

/// Screen_FadeUpdate takes the same amount from every pixel, and the next picture mixes with what is left.
@Test(.needsDisc, .needsMetal) @MainActor func fadeStaysInTheLastPicture() async throws {
    let first = try story(flags: [449]) { $0.afterimage == .holds }
    let painter = try StoryPainter(first)
    _ = try await painter.paint(first, combat: first.combat)
    let plain = try await painter.paint(first, combat: first.combat), taken = 40
    let blackness = Float(taken) / 255
    _ = try await painter.paint(first, combat: first.combat, afterimage: .records, blackness: blackness, time: 1)
    // The fade itself lies over the whole view and is not in this picture.
    let held = try await painter.paint(first, combat: first.combat, afterimage: .holds, time: 1.04)

    let error = zip(plain, held).reduce(0) { sum, pair in
        let expected = SIMD3<Int>.zero.replacing(with: pair.0 &- taken, where: pair.0 .> taken)
        return sum + (pair.1 &- expected).max() - min(0, (pair.1 &- expected).min())
    }
    #expect(plain.contains { $0.max() > 2 * taken })
    #expect(Double(error) / Double(plain.count) < 3, "\(Double(error) / Double(plain.count))")
}
