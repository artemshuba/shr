import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import Mods
@testable import SH1Game
@testable import SH1Rendering

/// Litter lies on the ground, gathers at the curbs and is the same on every run.
@Test(.needsDisc)
func litterGathersOnTheGround() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let gutters = StreetGutters(map.batches)
    let scatter = LitterScatter(map.batches, foliage: map.foliage, gutters: gutters)
    let again = LitterScatter(map.batches, foliage: map.foliage, gutters: gutters)
    #expect(scatter.pieces.map(\.center) == again.pieces.map(\.center))
    #expect((2_000...20_000).contains(scatter.pieces.count))
    #expect(
        Set(scatter.pieces.map(\.kind)) == Set(LitterLeaf.allCases.map { .leaf($0) } + [.note, .newspaper]))

    let street = StreetRay(map.batches)
    let grounded = scatter.pieces.filter {
        street.first(from: $0.center + [0, 0.05, 0], along: [0, -0.1, 0]) != nil
    }
    #expect(grounded.count == scatter.pieces.count)

    let leaves = scatter.pieces.filter {
        $0.kind == .leaf(.maple) || $0.kind == .leaf(.beech) || $0.kind == .leaf(.curled)
    }
    let green = leaves.filter { LitterArt.greens.contains($0.variant) }.count
    #expect(green * 2 > leaves.count && green * 4 < leaves.count * 3, "\(green) of \(leaves.count)")

    // The curb below a tree catches leaves all along. The rest of the road stays nearly clear.
    let besideCurb = scatter.pieces.filter { gutters.distance(at: $0.center).map { $0 < 0.5 } ?? false }
    let trees = (map.foliage?.sprites ?? []).map { SIMD2($0.center.x, $0.center.z) }
    let stretches = stride(from: 0, to: gutters.distances.count, by: 7).filter { gutters.distances[$0] < 0.1 }
        .map { gutters.center($0 % gutters.columns, $0 / gutters.columns) }
        .filter { point in trees.contains { simd_distance($0, point) < 3 } }
    let clean = stretches.filter { point in
        !besideCurb.contains { simd_distance(SIMD2($0.center.x, $0.center.z), point) < 1.5 }
    }
    #expect(stretches.count > 50 && clean.isEmpty, "\(clean.count) of \(stretches.count)")
}

/// Silt lies against the feet of the curbs, deep in some places and hardly at all in others.
@Test(.needsDisc)
func siltGathersUnevenlyAlongTheCurbs() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let gutters = StreetGutters(map.batches)
    let beside = gutters.distances.indices.filter { gutters.distances[$0] < StreetGutters.cell }
    #expect(beside.count > 2_000)

    let bare = beside.filter { gutters.catches[$0] < 0.1 }.count
    let deep = beside.filter { gutters.catches[$0] > 0.6 }.count
    #expect(bare * 10 > beside.count && deep * 10 > beside.count, "\(bare) and \(deep) of \(beside.count)")
    #expect(StreetGutters([]).distances.allSatisfy { $0 == StreetGutters.reach })

    let image = gutters.image()
    #expect(image.width == gutters.columns && image.height == gutters.rows)
}

/// The papers keep their own shape. The background of the picture on the table is cut away.
@Test(.needsDisc)
func litterUsesThePapersOfTheDisc() throws {
    let papers = try PaperPicture.all(in: TestDisc.library())
    #expect(papers.map(\.kind) == [.newspaper, .newspaper, .note])
    for paper in papers {
        let opaque = stride(from: 3, to: paper.rgba.count, by: 4).filter { paper.rgba[$0] != 0 }.count
        let share = Float(opaque) / Float(paper.width * paper.height)
        #expect((0.6...0.97).contains(share), "\(share)")
    }
    #expect(LitterArt(papers: papers).newspapers.count == 2 && LitterArt(papers: papers).notes.count == 1)
}

/// The litter follows the fog and lighting. While it is off, the picture is the one of a game without mods.
@Test(.needsDisc, .needsMetal)
@MainActor func litterComesAndGoes() async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    for _ in 0..<360 { world.advance(seconds: 1.0 / 120, controls: [.forward], running: true) }
    let plain = try Stage { _ in }, littered = try Stage(mods: [StreetLitter()]) { _ in }
    for stage in [plain, littered] { stage.install(world) }

    func pixels(_ stage: Stage) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            combat: world.combat)
        let size = CGSize(width: 560, height: 315)
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }

    let title = StreetLitter().title
    let original = try await pixels(plain)
    #expect(try await pixels(littered) == original)
    try littered.setMod(title, enabled: true)
    let first = try await pixels(littered)
    #expect(first != original)

    // Changes made while it is hidden reach it as well.
    try littered.setMod(title, enabled: false)
    #expect(try await pixels(littered) == original)
    try littered.setFog(.off)
    try littered.setLighting(.dynamic)
    try littered.setMod(title, enabled: true)
    #expect(try await pixels(littered) != first)
    try littered.setFog(.original)
    try littered.setLighting(.original)
    #expect(try await pixels(littered) == first)

    // With the lighting changed, the mod's version of the other street shader must also draw the plain street.
    try littered.setMod(title, enabled: false)
    for stage in [plain, littered] { try stage.setLighting(.dynamic) }
    #expect(try await pixels(littered) == pixels(plain))

    littered.install(world)
    #expect(try await pixels(littered) == original)
}

/// The mods that ship with the game fit together, and the Enhanced preset turns them on. Some work in the streets of the town only.
@Test(.needsDisc, .needsMetal)
@MainActor func enabledModsJoinTheEnhancedPreset() throws {
    let stage = try Stage(mods: EnabledMods.street) { _ in }
    #expect(stage.modTitles.isEmpty)

    let map = try TestDisc.map(.opening, loadStory: false)
    let peaceful = EnabledMods.street.filter { !$0.needsCombat }
    for (world, mods) in [
        (World(map: map, combatAssets: try TestDisc.combatAssets()), EnabledMods.street), (World(map: map), peaceful),
        (World(map: try TestDisc.map(.town, loadStory: false)), peaceful),
    ] {
        stage.install(world)
        #expect(stage.modTitles == mods.filter(\.hasSwitch).map(\.title))
        let enhanced = stage.settings(for: .enhanced), original = stage.settings(for: .original)
        #expect(stage.modTitles.allSatisfy { enhanced[mod: $0] && !original[mod: $0] })
    }

    stage.install(World(map: try TestDisc.map(.cafe, loadStory: false)))
    #expect(stage.modTitles == peaceful.filter { $0.hasSwitch && $0.locations.contains(.cafe) }.map(\.title))
    #expect(throws: StreetMods.ModError.self) { try stage.setMod(StreetLitter().title, enabled: true) }
}

/// The curbs of the first demo's street rise a little beyond the level that the map of the silt covers.
@Test(.needsDisc) func siltFollowsSlopingCurbs() throws {
    let location = try #require(Location(code: "2_00"))
    let gutters = StreetGutters(try TestDisc.map(location).batches), image = gutters.image()
    #expect(image.width == gutters.columns && image.height == gutters.rows)
}

/// The curbs of the old town slant. Every option can be turned on there.
@Test(.needsDisc, .needsMetal)
@MainActor func modsWorkInTheOldTown() throws {
    let stage = try Stage(mods: EnabledMods.street) { _ in }
    stage.install(World(map: try TestDisc.map(.town, loadStory: false), combatAssets: try TestDisc.combatAssets()))
    #expect(stage.modTitles.contains(StreetLitter().title))

    try stage.setLighting(.enhanced)
    for title in stage.modTitles { try stage.setMod(title, enabled: true) }
}
