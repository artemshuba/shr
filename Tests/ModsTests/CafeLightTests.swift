import AtomicBase
import SH1Assets
import SH1Game
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import Mods
@testable import SH1Rendering

/// The café has light of its own. The other locations keep the light of the streets.
@Test func onlyTheCafeIsLitByHand() throws {
    let mod = CafeLight()
    let light = try #require(mod.lighting(of: .cafe))
    #expect(simd_length(light.sky.toward) > 0.999 && light.sky.toward.x < 0 && light.sky.toward.y > 0)
    // Daylight comes in from the shop front only.
    #expect(light.panels.allSatisfy { $0.direction.x == 1 && $0.middle.x < 1.1 })

    for location in TestDisc.locations where location != .cafe {
        #expect(mod.lighting(of: location) == nil && Wind().draft(in: location) == nil)
    }
}

/// The light of the café is part of Enhanced and has no switch. The snow comes with the wind, and Original after Enhanced
/// leaves nothing behind.
@Test(.needsDisc, .needsMetal)
@MainActor func cafeOffersItsOwnOptions() throws {
    let wind = Wind().id
    let stage = try Stage(mods: EnabledMods.street, rooms: EnabledMods.rooms) { _ in }
    stage.install(World(map: try TestDisc.map(.cafe, loadStory: false)))
    // The mods of the town's streets stay outside.
    #expect(stage.modIDs == [HDTextures.id, GroundedFeet().id, wind] && CafeLight().switches.isEmpty)
    #expect(stage.supportsEnhancedLighting && !stage.supportsDynamicLighting && stage.supportsLayeredFog)

    let enhanced = stage.settings(for: .enhanced), original = stage.settings(for: .original)
    #expect(enhanced.lighting == .enhanced && enhanced.fog == .layered && enhanced[mod: wind])
    #expect(original.lighting == .original && !original[mod: wind])

    let nodes = stage.output.scene.root.children.count
    try stage.setLighting(.enhanced)
    #expect(stage.output.scene.root.children.count > nodes)
    #expect(stage.output.scene.renderSettings.shadow.isEnabled)
    try stage.setLighting(.original)
    #expect(stage.output.scene.root.children.count == nodes)
    #expect(!stage.output.scene.renderSettings.shadow.isEnabled)

    stage.install(World(map: try TestDisc.map(.town, loadStory: false)))
    #expect(stage.modIDs.filter { $0 == wind }.count == 1)
}

/// It snows in only after the Air Screamer has broken the windows. The flakes stay near them and lie on what is there.
@Test(.needsDisc, .needsMetal)
@MainActor func snowComesThroughTheBrokenWindows() throws {
    let map = try TestDisc.map(.cafe, loadStory: false)
    let draft = try #require(Wind().draft(in: .cafe))
    let snow = DraftSnow(draft, map: map, parent: Node(name: "Room"))
    let view = CameraView(CameraPose(position: [5, 1.6, -270], yaw: 0, pitch: 0), origin: .zero)
    func run(_ parts: Set<MapProp.Kind>, from start: Int) {
        for frame in start..<start + 600 {
            snow.update(parts: parts, time: Double(frame) / 60, view: view, origin: .zero, fov: 53, color: .one)
        }
    }

    run([.window], from: 0)
    #expect(snow.points.isEmpty)

    run([.brokenWindow], from: 600)
    let points = snow.points
    #expect(points.count > 40 && points.count < 400)
    #expect(points.allSatisfy { $0.x > 0.5 && $0.x < 0.9 + RoomHeights.reach && $0.y >= -0.01 && $0.y < 2.1 })
    // Below the panes stand the benches, with their seats well above the floor.
    #expect(points.contains { $0.y > 0.3 && $0.y < 0.9 })

    run([.window], from: 1200)
    #expect(snow.points.isEmpty)
}

/// The grid finds the top of a table and the floor beside it, and ignores what stands upright.
@Test func snowLiesOnTheHighestSurface() {
    func corner(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> { [x, y, z] }
    let opening = RoomDraft.Opening(from: [0, 1, 0], to: [0, 2, 1])
    var heights = RoomHeights([], around: opening, direction: [1, 0, 0])
    #expect(heights.height(at: [1, 0.5]) == 0)
    heights.cover(corner(0.5, 0.7, 0), corner(1.5, 0.7, 0), corner(0.5, 0.7, 1))
    heights.cover(corner(1.5, 0.7, 0), corner(1.5, 0.7, 1), corner(0.5, 0.7, 1))
    heights.cover(corner(2, 0, 0), corner(2, 0.9, 0), corner(2, 0, 1))
    #expect(heights.height(at: [1, 0.5]) == 0.7 && heights.height(at: [1.8, 0.5]) == 0)
    #expect(heights.height(at: [2, 0.5]) == 0 && heights.height(at: [90, 90]) == 0)
}

/// The light comes in through the panes, weakens toward the back of the room, and leaves the floor below a table dark.
@Test(.needsDisc)
func daylightFadesIntoTheCafe() throws {
    let map = try TestDisc.map(.cafe, loadStory: false), lighting = try #require(CafeLight().lighting(of: .cafe))
    let probes = RoomProbes(lighting, batches: map.batches + map.props.filter { $0.kind == .window }.flatMap(\.batches))
    let up = SIMD3<Float>(0, 1, 0), toWindows = SIMD3<Float>(-1, 0, 0)

    // The aisle from the door to the counter.
    let aisle = [1.5, 2.5, 3.5, 4.5].map { probes.light(at: [$0, 0, -269.5], facing: up).y }
    #expect(aisle == aisle.sorted(by: >) && aisle[0] > aisle[3] * 2)
    let harry = SIMD3<Float>(3, 1.2, -269.5)
    #expect(probes.light(at: harry, facing: toWindows).y > probes.light(at: harry, facing: -toWindows).y * 2)
    // Below the table of the middle booth.
    #expect(probes.light(at: [2.6, 0, -272.25], facing: up).y < aisle[1] / 2)

    // Nothing cuts across the floor: a hand's breadth changes little.
    let line = stride(from: Float(1.5), to: 5, by: 0.05).map { probes.light(at: [$0, 0, -269.5], facing: up).y }
    #expect(zip(line, line.dropFirst()).allSatisfy { abs($0 - $1) < 0.15 * max($0, $1) })
}

/// A ray finds the nearest triangle and knows which side it met.
@Test func raysMeetTheNearestTriangle() throws {
    func floor(_ y: Float) -> [SIMD3<Float>] { [[-1, y, -1], [-1, y, 3], [3, y, -1]] }
    let tracer = RoomTracer((0..<20).flatMap { floor(Float($0) / 10) })
    let down = try #require(tracer.first(from: [0, 3, 0], along: [0, -10, 0]))
    #expect(abs(down.distance - 0.11) < 0.001 && down.isFront && down.normal.y > 0.99)
    let up = try #require(tracer.first(from: [0, -1, 0], along: [0, 10, 0]))
    #expect(abs(up.distance - 0.1) < 0.001 && !up.isFront)
    #expect(tracer.isBlocked(from: [0, 3, 0], along: [0, -2, 0]))
    #expect(
        !tracer.isBlocked(from: [0, 3, 0], along: [0, -1, 0]) && !tracer.isBlocked(from: [5, 3, 5], along: [0, -9, 0]))
}
