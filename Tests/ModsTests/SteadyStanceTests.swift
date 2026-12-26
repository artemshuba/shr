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
    let stepping = hero.positions(sample: walk, style: style)
    for (from, to, reference) in [(idle, walk, resting), (walk, idle, stepping)] {
        let first = hero.positions(sample: to, from: from, blend: 0, style: style)
        #expect(first == reference)
        let half = hero.positions(sample: to, from: from, blend: 0.5, style: style)
        #expect(half != resting && half != stepping)
    }
}

/// How high the lower and the higher of Harry's boots are over the floor, in metres.
private struct BootHeights {
    /// The ankles in the skeleton of HB_BASE.
    private static let ankles = [14, 17]

    private let hero: CharacterModel
    private let style: (any PoseStyle)?
    private let boots: [[SIMD3<Float>]]

    init(_ hero: CharacterModel, style: (any PoseStyle)?) {
        self.hero = hero
        self.style = style
        let corners = hero.skin.parts.flatMap(\.corners)
        boots = Self.ankles.map { ankle in corners.filter { $0.joint == ankle }.map(\.point) }
    }

    func callAsFunction(_ sample: PoseSample, from previous: PoseSample? = nil, blend: Float = 1) -> [Float] {
        let pose = hero.skeleton(sample: sample, from: previous, blend: blend, style: style)
        return zip(Self.ankles, boots).map { ankle, boot in
            hero.rootHeight - (boot.map { pose[ankle].point($0).y }.max() ?? 0) / 256
        }.sorted()
    }
}

/// Every tenth of a key of a clip that repeats.
private func loop(_ keys: ClosedRange<Int>) -> [PoseSample] {
    keys.flatMap { key in
        (0..<10).map {
            PoseSample(frame: key, next: key == keys.upperBound ? keys.lowerBound : key + 1, fraction: Float($0) / 10)
        }
    }
}

/// On the disc the carrying boot of a walk hangs 3 to 5 cm over the floor most of the time.
@Test(.needsDisc) func walkingBootsTouchTheFloor() throws {
    let hero = try TestDisc.library().model("HERO")
    let steady = BootHeights(hero, style: try #require(PlantedBoots(hero))), original = BootHeights(hero, style: nil)
    let walk = loop(TownPlayer.Action.walk.animation.frames)

    #expect(walk.filter { original($0)[0] > 0.03 }.count > walk.count / 2)
    for sample in walk {
        let low = steady(sample)[0]
        #expect(low > -0.0001 && low < 0.005, "\(sample)")
    }
    // The other boot still swings over the floor.
    #expect(try #require(walk.map { steady($0)[1] }.max()) > 0.05)
}

/// On the disc a toe goes almost 6 cm into the floor at the end of a stride.
@Test(.needsDisc) func runningBootsStayOverTheFloor() throws {
    let hero = try TestDisc.library().model("HERO")
    let steady = BootHeights(hero, style: try #require(PlantedBoots(hero))), original = BootHeights(hero, style: nil)
    let run = loop(TownPlayer.Action.run.animation.frames)
    let heights = run.map { steady($0)[0] }

    #expect(try #require(run.map { original($0)[0] }.min()) < -0.05)
    #expect(try #require(heights.min()) > -0.0001)
    #expect(heights.filter { $0 < 0.005 }.count > run.count / 2)
    // Both feet leave the floor between two strides.
    #expect(try #require(heights.max()) > 0.05)
}

/// Harry hops with every stride of a run, with or without an encounter. The end of the stride on the disc reaches down
/// to the floor from there, so the boot must not come up with him.
@Test(.needsDisc, arguments: [true, false])
func hopsOfARunKeepTheBootsDown(inEncounter: Bool) throws {
    let resources = try TestDisc.combatAssets()
    let style = try #require(PlantedBoots(resources.hero))
    var world = World(
        map: try TestDisc.map(.opening, loadStory: false), combatAssets: inEncounter ? resources : nil)
    world.finishForExploration()
    #expect((world.combat != nil) == inEncounter)
    var hop: Float = 0, heights = [Float](), disc = [Float]()

    for tick in 0..<300 {
        world.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
        guard let player = world.visiblePlayer, player.action == .run, player.blend == 1, tick > 60 else { continue }

        let over = player.heightOverFloor
        hop = max(hop, over)
        disc.append(BootHeights(resources.hero, style: nil)(player.sample)[0] + over)
        heights.append(BootHeights(resources.hero, style: style.raised(by: over))(player.sample)[0] + over)
    }
    #expect(hop > 0.05)
    #expect(try #require(heights.min()) > -0.0001)
    // Two strides take 80 updates. In each of them a boot stands on the floor, which on the disc it never quite does.
    let stride = 40
    #expect(heights.count > 4 * stride)
    for start in 0...(heights.count - stride) {
        #expect(try #require(heights[start..<start + stride].min()) < 0.001, "From update \(start)")
    }
    #expect(try #require(disc.min()) > 0.005)
    #expect(zip(heights, disc).allSatisfy { $0 < $1 })
}

/// Neither a change of clips nor the link between two of them lifts Harry again.
@Test(.needsDisc) func changesOfStrideKeepTheFloor() throws {
    let hero = try TestDisc.library().model("HERO")
    let steady = BootHeights(hero, style: try #require(PlantedBoots(hero)))
    let idle = PoseSample(frame: 520), walk = PoseSample(frame: 5), run = PoseSample(frame: 28)

    // Between a walk and a run the legs pass through a pose of neither for a tenth of a second. On the disc both boots
    // are then almost 7 cm over the floor.
    let changes =
        [
            (idle, walk, 0.005), (walk, idle, 0.005), (run, idle, 0.005), (walk, run, 0.025), (run, walk, 0.025),
        ] as [(PoseSample, PoseSample, Float)]
    for (from, to, limit) in changes {
        for step in 0...20 {
            let share = Float(step) / 20
            let blended = steady(to, from: from, blend: share)[0]
            let linked = steady(PoseSample(frame: from.frame, next: to.frame, fraction: share))[0]
            for low in [blended, linked] { #expect(low > -0.0001 && low < limit, "\(from.frame) \(to.frame) \(share)") }
        }
    }
}

/// Falls and other clips off his feet stay as they are on the disc.
@Test(.needsDisc) func fallsStayAsOnTheDisc() throws {
    let hero = try TestDisc.library().model("HERO")
    let style = try #require(PlantedBoots(hero))
    for key in 387...456 {
        #expect(hero.positions(sample: PoseSample(frame: key), style: style) == hero.positions(frame: key))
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
