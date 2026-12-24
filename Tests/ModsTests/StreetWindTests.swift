import AtomicBase
import AtomicEnvironment
import Foundation
import Metal
import SH1TestSupport
import SHCore
import Testing
import simd
@testable import Mods
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// A light breeze always blows, in puffs and never as a storm, and it is the same on every run.
@Test func breezeNeverStopsForLong() {
    var weather = GustyWeather(), again = GustyWeather()
    let place = SIMD2<Float>(10, -200), rate = 30
    var calm = 0, longestCalm = 0, strongest: Float = 0, sharpest: Float = 0, total: Float = 0
    var before: SIMD2<Float>?
    let frames = 600 * rate
    for frame in 0..<frames {
        let time = Double(frame) / Double(rate)
        weather.advance(to: time, around: place)
        again.advance(to: time, around: place)
        let flow = weather.velocity(at: place), speed = simd_length(flow)
        #expect(flow == again.velocity(at: place))
        calm = speed < 1 ? calm + 1 : 0
        longestCalm = max(longestCalm, calm)
        strongest = max(strongest, speed)
        sharpest = max(sharpest, before.map { simd_distance($0, flow) } ?? 0)
        total += speed
        before = flow
    }
    #expect(longestCalm < 12 * rate, "\(longestCalm / rate) s")
    #expect((2.5...5).contains(strongest), "\(strongest)")
    #expect((1...2.2).contains(total / Float(frames)), "\(total / Float(frames))")
    // It swells and turns, and never jumps.
    #expect(sharpest < 0.15, "\(sharpest)")

    // A clock that starts over is no reason for a jump.
    let last = weather.velocity(at: place)
    weather.advance(to: 0, around: place)
    #expect(weather.velocity(at: place) == last)
}

/// The kernel and its counterpart on the processor place every vertex alike. Litter at rest has the shape and the
/// normals that it was made with, and litter in the air never shows a dark back.
@Test(.needsMetal) func litterIsPlacedAlikeOnBothProcessors() throws {
    let art = LitterArt(papers: [])
    let pieces = (0..<12).map { index in
        LitterPiece(
            center: [Float(index), 0.1, -3], kind: .leaf([.maple, .twig, .curled][index % 3]), variant: index % 6,
            radius: 0.08, yaw: Float(index), fold: 0.3)
    }
    let deformer = LitterDeformer.make(pieces.map { LitterMesh.vertices([$0], art: art, origin: $0.center) })
    func places(_ turns: [simd_quatf], eye: SIMD4<Float>) -> [SIMD4<Float>] {
        zip(pieces, turns).reduce(into: [eye]) { places, item in
            let (center, turn) = LitterDeformer.parameters(center: item.0.center, turn: item.1)
            places += [center, turn]
        }
    }
    func vector(_ v: Vector3) -> SIMD3<Float> { [v.x, v.y, v.z] }

    let still = [simd_quatf](repeating: simd_quatf(angle: 0, axis: [0, 1, 0]), count: pieces.count)
    let resting = deformer.evaluate(deformer.restVertices, places(still, eye: LitterDeformer.above))
    for (vertex, original) in zip(resting, LitterMesh.vertices(pieces, art: art, origin: .zero)) {
        #expect(simd_distance(vector(vertex.position), vector(original.position)) < 1e-5)
        #expect(simd_distance(vector(vertex.normal), vector(original.normal)) < 1e-5)
        #expect(vertex.uv == original.uv)
    }

    let turns = pieces.indices.map { simd_quatf(angle: Float($0) * 0.55, axis: simd_normalize([1, 0.2, Float($0)])) }
    let eye = SIMD4<Float>(4, 1.7, 1, 1), parameters = places(turns, eye: eye)
    let expected = deformer.evaluate(deformer.restVertices, parameters)
    for first in stride(from: 0, to: expected.count, by: 3) {
        let corners = expected[first..<first + 3].map { vector($0.position) }
        let face = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
        #expect(simd_dot(face, SIMD3(eye.x, eye.y, eye.z) - corners[0]) > -1e-5)
    }

    let device = try #require(MTLCreateSystemDefaultDevice())
    let function = try #require(
        try deformer.kernel.makeLibrary(device).makeFunction(name: deformer.kernel.functionName))
    let pipeline = try device.makeComputePipelineState(function: function)
    let length = expected.count * MemoryLayout<Vertex>.stride
    let output = try #require(device.makeBuffer(length: length, options: .storageModeShared))
    let command = try #require(device.makeCommandQueue()?.makeCommandBuffer())
    let encoder = try #require(command.makeComputeCommandEncoder())
    encoder.setComputePipelineState(pipeline)
    encoder.setBuffer(
        device.makeBuffer(bytes: deformer.restVertices, length: length), offset: 0,
        index: MeshDeformationKernel.restVertexBufferIndex)
    encoder.setBuffer(output, offset: 0, index: MeshDeformationKernel.deformedVertexBufferIndex)
    encoder.setBytes(
        parameters, length: parameters.count * MemoryLayout<SIMD4<Float>>.stride,
        index: MeshDeformationKernel.parameterBufferIndex)
    let owners = [UInt8](deformer.constants[0])
    encoder.setBuffer(
        device.makeBuffer(bytes: owners, length: owners.count), offset: 0,
        index: MeshDeformationKernel.firstConstantBufferIndex)
    encoder.dispatchThreads(
        MTLSize(width: expected.count, height: 1, depth: 1),
        threadsPerThreadgroup: MTLSize(width: 8, height: 1, depth: 1))
    encoder.endEncoding()
    command.commit()
    command.waitUntilCompleted()

    let placed = output.contents().bindMemory(to: Vertex.self, capacity: expected.count)
    for (index, vertex) in expected.enumerated() {
        #expect(simd_distance(vector(placed[index].position), vector(vertex.position)) < 1e-4)
        #expect(simd_distance(vector(placed[index].normal), vector(vertex.normal)) < 1e-3)
        #expect(placed[index].uv == vertex.uv)
    }
}

/// The litter in front of the player where Combat Test begins, and the camera there.
@MainActor private struct LitteredStreet {
    let litter: LooseLitter
    let ground: StreetGround
    var world: World
    var view: CameraView { CameraView(world.camera) }
    var places: [SIMD3<Float>] { litter.bodies.bodies.map(\.position) }

    init() throws {
        let map = try TestDisc.map(.opening, loadStory: false)
        let scatter = LitterScatter(map.batches, foliage: map.foliage, gutters: StreetGutters(map.batches))
        ground = StreetGround(map.batches, cell: StreetGround.fineCell)
        litter = LooseLitter(
            scatter.pieces, isPlaced: true, art: LitterArt(papers: []),
            material: ShaderMaterial(shaderID: "unused", fallbackLightingEnabled: false), ground: ground, origin: .zero,
            name: "Litter")
        world = World(map: map, combatAssets: try TestDisc.combatAssets())
    }

    func isInView(_ place: SIMD3<Float>) -> Bool {
        simd_distance(place, view.eye) < 14 && !litter.isHidden(place, from: view)
    }

    func height(over place: SIMD3<Float>) -> Float { place.y - (ground.height(at: [place.x, place.z]) ?? place.y) }
}

/// The breeze always moves some of the litter in view and never throws it up. The street does not run empty.
@Test(.needsDisc)
@MainActor func breezeStirsTheLitter() throws {
    var street = try LitteredStreet()
    for _ in 0..<240 { street.world.advance(seconds: 1.0 / 120, controls: [.forward], running: true) }
    let litter = street.litter, view = street.view
    let visible = street.places.count(where: street.isInView)
    #expect(visible > 200)

    var weather = GustyWeather(), before = street.places
    var stirred = Set<Int>(), fewest = Int.max, most = 0, fastest: Float = 0, heights = [Float]()
    let rate = 30
    for step in 0..<90 * rate {
        var frame = StreetFrame(view: view, strayShots: nil, time: Double(step) / Double(rate), walkers: [])
        weather.advance(to: frame.time, around: [view.eye.x, view.eye.z])
        let air = weather
        frame.wind = { air.velocity(at: $0) }
        litter.update(frame)

        for index in litter.bodies.awake {
            let place = litter.bodies.bodies[index].position
            let way = simd_distance(place, before[index])
            if way > 0.002, way < 1, street.isInView(place) {
                stirred.insert(index)
                fastest = max(fastest, (place.y - before[index].y) * Float(rate))
                heights.append(street.height(over: place))
            }
            before[index] = place
        }
        if step % (5 * rate) == 5 * rate - 1 {
            fewest = min(fewest, stirred.count)
            most = max(most, stirred.count)
            stirred.removeAll()
        }
    }
    #expect(fewest >= 10, "\(fewest)")
    #expect(most * 4 < visible * 3, "\(most) of \(visible)")
    #expect(fastest < 1.8, "\(fastest)")
    heights.sort()
    #expect(heights[heights.count * 95 / 100] < 0.2, "\(heights[heights.count * 95 / 100])")

    let left = street.places.count(where: street.isInView)
    #expect(left * 3 > visible * 2, "\(left) of \(visible)")
}

/// Harry's feet brush the leaves a little aside. Without wind nothing else moves.
@Test(.needsDisc)
@MainActor func feetBrushTheLitterAside() throws {
    var street = try LitteredStreet()
    let litter = street.litter, homes = street.places
    func update(_ walker: SIMD3<Float>) {
        litter.update(
            StreetFrame(view: street.view, strayShots: nil, time: street.world.sceneTime, walkers: [walker]))
    }

    var path = [SIMD3<Float>](), highest: Float = 0
    for step in 0..<900 {
        let runs = (120..<780).contains(step)
        street.world.advance(seconds: 1.0 / 60, controls: runs ? [.forward] : [], running: true)
        let harry = try #require(street.world.visiblePlayer).position
        path.append(harry)
        update(harry)
        if step == 119 { #expect(street.places == homes) }
        for index in litter.bodies.awake {
            highest = max(highest, street.height(over: litter.bodies.bodies[index].position))
        }
    }

    let places = street.places
    let moved = homes.indices.filter { places[$0] != homes[$0] }
    let ways = moved.map { simd_distance(places[$0], homes[$0]) }.sorted()
    #expect(moved.count > 20, "\(moved.count)")
    #expect((0.05...0.4).contains(ways[ways.count / 2]) && (ways.last ?? 9) < 1.2, "\(ways)")
    #expect(highest < 0.2, "\(highest)")
    for index in moved { #expect(path.contains { simd_distance($0, homes[index]) < 1 }) }
    #expect(litter.bodies.awake.isEmpty)

    // Someone who was moved by the game has not walked.
    update(path[0])
    #expect(litter.bodies.awake.isEmpty)
}

/// With both options on, the picture changes when a gust passes. Without the wind the litter lies still.
@Test(.needsDisc, .needsMetal)
@MainActor func windReachesTheLitterOfTheOtherMod() async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    for _ in 0..<240 { world.advance(seconds: 1.0 / 120, controls: [.forward], running: true) }
    let stage = try Stage(mods: [StreetLitter(), StreetWind()]) { _ in }
    stage.install(world)

    func pixels(after seconds: ClosedRange<Double>) async throws -> [UInt8] {
        for time in stride(from: seconds.lowerBound, through: seconds.upperBound, by: 1.0 / 30) {
            stage.render(
                camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
                sceneTime: time)
        }
        return try #require(await stage.output.renderImage(size: CGSize(width: 560, height: 315), shaderTime: 0))
            .rgba8Pixels
    }

    try stage.setMod(StreetLitter().title, enabled: true)
    let still = try await pixels(after: 0...0.1)
    #expect(try await pixels(after: 0.1...12) == still)
    #expect(stage.wind == nil)
    try stage.setMod(StreetWind().title, enabled: true)
    #expect(try await pixels(after: 12...26) != still)

    // The snow of the world asks for the wind here, and it stops with the option.
    let wind = try #require(stage.wind), eye = world.camera.position
    #expect(simd_length(wind([eye.x, eye.z])) > 0)
    try stage.setMod(StreetWind().title, enabled: false)
    _ = try await pixels(after: 26...26.1)
    #expect(stage.wind == nil)
}
