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

private let size = CGSize(width: 320, height: 240)

/// Enhanced draws its own flames and embers, and the original look keeps the sprites.
@Test(.needsDisc, .needsMetal)
@MainActor func pitFlameBelongsToEnhanced() async throws {
    let pit = try BurningPit()
    _ = try await pit.picture()
    let sprites = try pit.part("Pit fire").mesh.vertices.count
    #expect(!pit.isVisible("Pit flame") && !pit.isVisible("Pit embers") && sprites > 1000)

    try pit.stage.setLighting(.enhanced)
    let first = try await pit.picture()
    #expect(pit.isVisible("Pit flame") && pit.isVisible("Pit embers"))
    #expect(!pit.isVisible("Pit fire"))

    // The flames move with the clock of the scene, which stands still in a pause.
    #expect(try await pit.picture() == first)
    let later = try await pit.picture(time: 0.2)
    #expect(pit.difference(first, later) > 5)

    // They light up the middle of the picture, and without a fire nothing is left of them.
    let out = try await pit.picture(isBurning: false)
    #expect(!pit.isVisible("Pit flame") && !pit.isVisible("Pit embers") && pit.difference(first, out) > 20)

    try pit.stage.setLighting(.original)
    _ = try await pit.picture()
    #expect(!pit.isVisible("Pit flame") && !pit.isVisible("Pit embers"))
    #expect(try pit.part("Pit fire").mesh.vertices.count == sprites)
}

/// The embers glow in the picture above the flames, where nothing else is.
@Test(.needsDisc, .needsMetal)
@MainActor func pitEmbersGlow() async throws {
    let pit = try BurningPit()
    try pit.stage.setLighting(.enhanced)
    let eye: SIMD3<Float> = [0, 4.7, 3.5]
    // In the renderer's space, whose origin is the middle of the pit.
    let view = CameraView(CameraPose(position: eye, yaw: 0, pitch: 0))
    let half = SIMD2(Float(size.width), Float(size.height)) / 2, scale = half.y / tan(pit.world.defaultFOV * .pi / 360)
    var seen = 0
    for time in [7.0, 9, 11] {
        let picture = try await pit.picture(
            CameraPose(position: FirePit.center + eye, yaw: 0, pitch: 0), time: time)
        for ember in PitEmber.shown(at: time) where ember.position.y > 3.8 && ember.heat > 0.3 {
            let way = ember.position - view.eye, depth = simd_dot(way, view.forward)
            let x = Int(half.x + simd_dot(way, view.right) / depth * scale)
            let y = Int(half.y - simd_dot(way, view.up) / depth * scale)
            guard (2..<Int(size.width) - 2).contains(x), (2..<Int(size.height) - 2).contains(y) else { continue }

            let red = (y - 1...y + 1).flatMap { row in
                (x - 1...x + 1).map { picture[(row * Int(size.width) + $0) * 4] }
            }
            #expect(try #require(red.max()) > 40, "\(ember)")
            seen += 1
        }
    }
    #expect(seen >= 10)
}

/// The figure in the pit stands between the layers, from wherever one looks, and the layers face the viewer.
@Test(.needsDisc, .needsMetal)
@MainActor func pitFlameSurroundsTheFigure() async throws {
    let pit = try BurningPit()
    try pit.stage.setLighting(.enhanced)
    let eyes: [SIMD3<Float>] = [[0, 2, 5], [4, 1.8, 0], [-3, 6, -3]]
    for eye in eyes {
        let camera = CameraPose(
            position: FirePit.center + eye, yaw: atan2(eye.x, eye.z), pitch: atan2(eye.y - 1.8, simd_length(eye)))
        _ = try await pit.picture(camera)
        let vertices = try pit.part("Pit flame").mesh.vertices.map {
            SIMD3($0.position.x, $0.position.y, $0.position.z)
        }
        // The renderer's origin is the middle of the pit.
        let middle = vertices.reduce(.zero, +) / Float(vertices.count)
        #expect(simd_length(middle - [0, middle.y, 0]) < 0.01 && (1.5...2.5).contains(middle.y))

        let away = simd_normalize(middle - eye)
        let depths = vertices.map { simd_dot($0 - middle, away) }
        for layer in stride(from: 0, to: depths.count, by: 6) {
            let part = depths[layer..<layer + 6]
            #expect(try #require(part.max()) - #require(part.min()) < 0.01)
        }
        #expect(try #require(depths.min()) < -0.6 && #require(depths.max()) > 0.6)
    }
}

/// In the original the flames are bright and almost hide the figure. In Enhanced they are as bright and hide it more.
@Test(.needsDisc, .needsMetal)
@MainActor func pitFlameHidesTheFigure() async throws {
    let pit = try BurningPit()
    // The first look at the figure without a fire proves that it is there to be hidden.
    let bare = try await pit.picture(isBurning: false)
    pit.showFigure(false)
    #expect(pit.difference(bare, try await pit.picture(isBurning: false)) > 3)

    var seen = [Float](), levels = [Float]()
    for look in [LightingMode.original, .enhanced] {
        try pit.stage.setLighting(look)
        var sums = SIMD2<Float>.zero
        for time in [7, 7.7, 8.4] {
            pit.showFigure(true)
            let picture = try await pit.picture(time: time)
            pit.showFigure(false)
            sums += [pit.difference(picture, try await pit.picture(time: time)), pit.level(picture)]
        }
        seen.append(sums.x / 3)
        levels.append(sums.y / 3)
    }
    #expect(seen[1] < 0.8 * seen[0], "\(seen)")
    #expect(levels[1] > 0.9 * levels[0], "\(levels)")
}

/// A live frame would draw a plain surface until the shader is ready.
@Test(.needsDisc, .needsMetal)
@MainActor func pitHasItsShadersReady() throws {
    struct Pipeline: Hashable {
        let shader: String
        let isBlended: Bool

        init(_ material: ShaderMaterial) {
            shader = material.shaderID
            isBlended = material.rasterBlendMode == .alphaBlend
        }
    }
    let pit = try BurningPit()
    func pipelines(_ isWarmup: Bool) -> Set<Pipeline> {
        let nodes = pit.nodes.filter { ($0.name == "Shader warm-up") == isWarmup && (!isWarmup || $0.isVisible) }
        return Set(
            nodes.compactMap { $0.getComponent(MeshComponent.self)?.material as? ShaderMaterial }
                .filter { $0.shaderID.hasPrefix("shr.map1_s05") }.map(Pipeline.init))
    }
    // Already before the player turns Enhanced on.
    let ready = pipelines(true)
    try pit.stage.setLighting(.enhanced)
    let used = pipelines(false)
    #expect(used.count == 4 && ready.isSuperset(of: used), "\(used.subtracting(ready))")
}

@MainActor private final class BurningPit {
    let stage: Stage
    private(set) var world: World
    private let hero: CharacterModel
    /// The meshes that hold the figure, as the map has them.
    private var whole = [(part: MeshComponent, mesh: Mesh)]()

    var nodes: [Node] {
        func below(_ node: Node) -> [Node] { node.children + node.children.flatMap(below) }
        return below(stage.output.scene.root)
    }

    init() throws {
        let resources = try TestDisc.combatAssets()
        world = World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources)
        hero = resources.hero
        stage = try Stage { _ in }
        stage.install(world)
        for _ in 0..<120 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    }

    func isVisible(_ name: String) -> Bool { nodes.contains { $0.name == name && $0.isVisible } }

    func part(_ name: String) throws -> MeshComponent {
        try #require(nodes.first { $0.name == name }?.getComponent(MeshComponent.self))
    }

    /// - Parameter camera: Looks at the fire from the front if there is none.
    func picture(_ camera: CameraPose? = nil, time: Double = 0, isBurning: Bool = true) async throws -> [UInt8] {
        let front = CameraPose(position: FirePit.center + [0, 1.8, 4], yaw: 0, pitch: 0)
        // The first frame after a change still compiles and uploads.
        for _ in 0..<2 {
            stage.render(
                camera: camera ?? front, fov: world.defaultFOV, player: nil, hero: hero, sceneTime: time,
                combat: world.combat, pit: isBurning ? world.pit : nil)
            _ = await stage.output.renderImage(size: size, shaderTime: 0)
        }
        return try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }

    /// Takes the figure in the fire out of the room's meshes, or puts it back.
    func showFigure(_ isShown: Bool) {
        if whole.isEmpty {
            for node in nodes where node.name != "Shader warm-up" && !node.name.hasPrefix("Pit ") {
                guard let part = node.getComponent(MeshComponent.self),
                    part.mesh.vertices.contains(where: Self.isFigure)
                else { continue }
                whole.append((part, part.mesh))
            }
        }

        for (part, mesh) in whole {
            part.mesh = mesh
            guard !isShown else { continue }

            part.mesh.mutateVertices { vertices in
                for index in vertices.indices where Self.isFigure(vertices[index]) { vertices[index].position = .zero }
            }
        }
    }

    /// The mean 8-bit level in the middle of a picture.
    func level(_ picture: [UInt8]) -> Float { difference(picture, Array(repeating: 0, count: picture.count)) }

    /// The mean distance of two pictures in the middle, in 8-bit levels.
    func difference(_ one: [UInt8], _ other: [UInt8]) -> Float {
        let width = Int(size.width), rows = 60..<180, columns = 130..<190
        var sum = 0
        for y in rows {
            for x in columns {
                let start = (y * width + x) * 4
                for channel in start..<start + 3 { sum += abs(Int(one[channel]) - Int(other[channel])) }
            }
        }
        return Float(sum) / Float(3 * rows.count * columns.count)
    }

    /// It stands in the middle of the pit, which is the renderer's origin.
    private static func isFigure(_ vertex: Vertex) -> Bool {
        hypot(vertex.position.x, vertex.position.z) < 0.6 && (0.7...3.6).contains(vertex.position.y)
    }
}
