import SH1TestSupport
import SHCore
import Testing
import simd
@testable import Mods
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

@Test(.needsDisc)
func idleBootContacts() throws {
    let hero = try TestDisc.library().model("HERO")
    let style = try #require(PlantedBoots(hero))
    let frames = HeroStance.frames
    let start = hero.positions(sample: PoseSample(frame: frames.lowerBound), style: style)
    // The bottom 5 cm are below both trouser cuffs. Track the same vertices
    // through every frame, rather than picking a new lowest vertex each time.
    let boots = start.indices.filter { start[$0].y / 256 + hero.rootHeight < 0.05 }
    for side: Float in [-1, 1] {
        let sole = try #require(boots.filter { start[$0].x * side > 0 }.map { start[$0].y }.min())
        #expect(abs(sole / 256 + hero.rootHeight) < 0.00001)
    }

    var maxSlip: Float = 0, upperMotion: Float = 0
    let head = try #require(start.indices.max { start[$0].y < start[$1].y })
    let chest = try #require(
        start.indices.min {
            simd_distance(start[$0], [0, 85, -35]) < simd_distance(start[$1], [0, 85, -35])
        })
    var headPath = [SIMD3<Float>]()
    var chestHeight = [Float]()
    for frame in frames {
        let next = frame == frames.upperBound ? frames.lowerBound : frame + 1
        for step in 0..<12 {
            let sample = PoseSample(frame: frame, next: next, fraction: Float(step) / 12)
            let vertices = hero.positions(sample: sample, style: style)
            headPath.append(vertices[head] / 256)
            chestHeight.append(vertices[chest].y / 256)
            for i in boots { maxSlip = max(maxSlip, simd_distance(start[i], vertices[i]) / 256) }
            upperMotion = max(upperMotion, simd_distance(start[head], vertices[head]) / 256)
        }
    }
    print("Idle boot drift \(maxSlip) m, head motion \(upperMotion) m")
    #expect(maxSlip < 0.00001)
    #expect(upperMotion > 0.005)
    let rise = try #require(chestHeight.max()) - #require(chestHeight.min())
    #expect(rise > 0.015)

    // At 120 Hz the change in displacement must stay small even when
    // crossing a 10 Hz ANM key or wrapping back to the first frame.
    let deltas = headPath.indices.map { headPath[($0 + 1) % headPath.count] - headPath[$0] }
    let changes = deltas.indices.map { simd_distance(deltas[$0], deltas[($0 + 1) % deltas.count]) }
    let worst = try #require(changes.max())
    #expect(worst < 0.00002)

    let idle = PoseSample(frame: 526), walk = PoseSample(frame: 8)
    let resting = hero.positions(sample: idle, style: style)
    let stepping = hero.positions(frame: walk.frame)
    #expect(stepping == hero.positions(sample: walk, style: style))
    for (from, to, reference) in [(idle, walk, resting), (walk, idle, stepping)] {
        let first = hero.positions(sample: to, from: from, blend: 0, style: style)
        #expect(first == reference)
        let half = hero.positions(sample: to, from: from, blend: 0.5, style: style)
        #expect(half != resting && half != stepping)
    }
}

/// Without the mod Harry stands as the keys of the disc have him. The option works in the streets and indoors.
@Test(.needsDisc, .needsMetal)
@MainActor func steadyStanceIsAnOption() async throws {
    let title = SteadyStance().title
    let resources = try TestDisc.combatAssets()
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let bare = RoadScene(stage: try Stage { _ in }, world: world, hero: resources.hero)
    let stage = try Stage(mods: [SteadyStance()]) { _ in }
    let street = RoadScene(stage: stage, world: world, hero: resources.hero)

    // The first frame of a stage may round a pixel differently.
    for scene in [bare, street] { _ = try await scene.picture(.original) }

    let original = try await bare.picture(.original).pixels
    #expect(stage.modTitles == [title])
    #expect(!stage.settings(for: .original)[mod: title] && stage.settings(for: .enhanced)[mod: title])
    #expect(try await street.picture(.original).pixels == original)
    try stage.setMod(title, enabled: true)
    #expect(try await street.picture(.original).pixels != original)
    try stage.setMod(title, enabled: false)
    #expect(try await street.picture(.original).pixels == original)

    stage.install(World(map: try TestDisc.map(.cafe, loadStory: false)))
    #expect(stage.modTitles == [title])
}
