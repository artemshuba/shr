import AtomicBase
import Foundation
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// Harry's own body covers the flashlight from behind, and a wall covers it from anywhere.
@Test(.needsDisc)
@MainActor func lampOcclusionByBodiesAndWalls() throws {
    let resources = try TestDisc.combatAssets()
    let map = try TestDisc.map(.opening, loadStory: false)
    var world = World(map: map, combatAssets: resources)
    world.reset(combatRules: CombatRules())
    for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }

    let player = try #require(world.visiblePlayer)
    let pose = try #require(resources.hero.pose(sample: player.sample))
    let place = player.position + [0, resources.hero.rootHeight, 0]
    let lamp = NightStreet.Lamp(pose: pose, at: place, yaw: player.yaw)
    let body = LampOcclusion.Body(
        skin: resources.hero.skin, atlas: resources.hero.atlas, pose: pose, position: place, yaw: player.yaw,
        fade: nil)
    let occlusion = LampOcclusion(street: map, origin: .zero)
    let ahead = simd_normalize(SIMD3(lamp.direction.x, 0, lamp.direction.z))

    // Plain values, since a failed expectation would describe the whole street.
    func hides(_ point: SIMD3<Float>, from offset: SIMD3<Float>, _ bodies: [LampOcclusion.Body]) -> Bool {
        occlusion.hides(
            .init(position: point, direction: lamp.direction), light: .on,
            view: looking(at: point, from: point + offset), bodies: bodies, effects: .init())
    }
    let front = hides(lamp.position, from: ahead * 2, [body])
    let back = hides(lamp.position, from: ahead * -2, [body])
    let alone = hides(lamp.position, from: ahead * -2, [])
    #expect(!front && back && !alone)

    // The road between the eye and a point under it.
    let buried = hides(player.position - [0, 0.5, 0], from: [0, 2, 0], [])
    #expect(buried)
}

/// A horse of the merry-go-round covers the lamp from where it is, and only from there.
@Test(.needsDisc)
@MainActor func lampOcclusionByMovingParts() throws {
    let origin = SIMD3<Float>(20, 0, -100)
    let occlusion = LampOcclusion(street: try TestDisc.map(.carousel, loadStory: false), origin: origin)
    // Off to the side of the wall in the middle, on its floor.
    let lamp = SIMD3<Float>(4, 1.2, 3.5)
    func hides(_ parts: [MovingPart]) -> Bool {
        occlusion.hides(
            .init(position: lamp, direction: [0, 0, 1]), light: .on,
            view: looking(at: lamp, from: lamp + [0, 0, 2]), bodies: [], moving: parts, effects: .init())
    }
    func horse(at point: SIMD3<Float>) -> MovingPart {
        let place = point + origin
        return MovingPart(
            .outerHorse, at: SIMD3(Int(place.x * 4096), Int(-place.y * 4096), Int(-place.z * 4096)), yaw: 0)
    }

    #expect(!hides([]))
    #expect(hides([horse(at: [4, 1.2, 4.5])]))
    #expect(!hides([horse(at: [4, 1.2, 2.5])]) && !hides([horse(at: [7, 1.2, 4.5])]))
}

/// What a function of the map puts into it covers the lamp like the street itself: the wall that hides the altar room of
/// the antique shop.
@Test(.needsDisc)
@MainActor func lampOcclusionByPlacedObjects() throws {
    let map = try TestDisc.map(Location(MapName(4, 1)))
    // High above the shop, so that nothing else is in the way.
    let wall = PlacedObject(model: "WALLX_HI", position: [0, -50, 0], turn: .zero)
    let batches = try #require(map.objects).batches(of: wall)
    let corners = batches.flatMap(\.corners), places = corners.map(\.position)
    let middle = (places.reduce(places[0], simd_min) + places.reduce(places[0], simd_max)) / 2
    // Into the wall from the side that it shows.
    let way = -simd_normalize(corners.map(\.normal).reduce(.zero, +))
    let lamp = way, occlusion = LampOcclusion(street: map, origin: middle)

    func hides(_ objects: [StreetRay], from eye: SIMD3<Float>) -> Bool {
        occlusion.hides(
            .init(position: lamp, direction: way), light: .on, view: looking(at: lamp, from: eye), bodies: [],
            objects: objects, effects: .init())
    }
    let shape = StreetRay(batches)
    #expect(hides([shape], from: -way) && !hides([], from: -way))
    #expect(!hides([shape], from: 2 * way))
}

/// The crowns cover the lamp with their leaves and not with the holes between them.
@Test(.needsDisc)
@MainActor func lampOcclusionByCrowns() throws {
    let map = try TestDisc.map(.opening, loadStory: false)
    let foliage = try #require(map.foliage), atlas = foliage.atlas
    let occlusion = LampOcclusion(street: map, origin: .zero), street = StreetRay(map.batches)
    // The first tree. Every tree has twelve or five sprites, and only they stand around it.
    let sprite = foliage.sprites[0]
    let tree = foliage.sprites.filter { $0.anchor == sprite.anchor }
    let eye = sprite.anchor + SIMD3(1, 4, 9)
    var covered = 0, open = 0, wrong = 0
    for step in 0..<400 {
        let spread = SIMD3(Float(step % 20) - 9.5, Float(step / 20) - 9.5, 0) * 0.35
        let target = sprite.center + spread - SIMD3(0, 0, 3)
        let view = looking(at: target, from: eye), ray = target - eye
        // Buildings and branches may stand there too, so a wall decides nothing here.
        guard street.first(from: eye, along: ray) == nil else { continue }

        // The triangles that Stage draws, one by one.
        let expected = tree.contains { sprite in
            let x = view.pictureRight * sprite.halfWidth, y = view.pictureUp * sprite.halfHeight
            let corners = [y, x, -x, -y].map { sprite.foot + y + $0 }
            return [[0, 1, 2], [2, 1, 3]].contains { triangle in
                let points = triangle.map { corners[$0] }
                guard let crossing = RayCrossing(points[...], from: eye, along: ray) else { return false }

                return atlas.isOpaque(at: crossing.blend(triangle.map { foliage.uvs[$0] }))
            }
        }
        let hidden = occlusion.hides(
            .init(position: target, direction: [0, 0, 1]), light: .on, view: view, bodies: [], effects: .init())
        covered += expected ? 1 : 0
        open += expected ? 0 : 1
        wrong += hidden == expected ? 0 : 1
    }
    #expect(covered > 40 && open > 40 && wrong == 0, "\(covered) \(open) \(wrong)")
}

/// The test of the original, for blood, for smoke, which only adds, and for the cord of a motor.
@Test(.needsDisc, .needsMetal, arguments: Effect.allCases)
@MainActor private func lampOcclusionByEffects(_ effect: Effect) async throws {
    let picture = try WhitePicture()
    let renderer = try #require(picture.output.runtime.renderer as? MetalRenderer)
    #expect(try CombatPalette.register(on: renderer))
    let resources = try TestDisc.combatAssets(), root = picture.output.scene.root
    let particles = CombatParticles(parent: root, atlas: resources.effects, programmable: true)
    particles.setNight(.on)
    let beams = BeamMesh(parent: root, atlas: resources.beamAtlas, programmable: true)

    let view = picture.view, center = view.forward * 1.5, bare = BloodSurface(height: 0, material: 0)
    var effects = CombatEffects(), random = CombatRandom()
    switch effect {
    case .blood:
        effects.hit(
            at: center, size: 3, owner: 0, anchor: center, camera: picture.camera, surface: { _ in bare },
            random: &random)
    case .smoke: effects.smoke(at: center, weapon: .shotgun, random: &random)
    case .cord:
        beams.update(
            nil, cord: StarterCord(right: center + view.right * 0.4, left: center - view.right * 0.4, player: center),
            view: view, origin: .zero, fov: WhitePicture.fov)
    }
    for _ in 0..<4 {
        effects.advance(
            CombatStep(vCount: 625), camera: picture.camera, surface: { _ in bare }, random: &random,
            center: { _ in center })
    }
    particles.update(effects, view: view, origin: .zero, fog: false)

    let (dimmed, wrong) = try await picture.compare(darkest: 255) { ray in
        !WhitePixel.staysWhite(under: particles.layers(on: ray) + beams.layers(on: ray))
    }
    // The two sides may round the border of a texel differently.
    let isRight =
        switch effect {
        case .blood: dimmed > 200 && wrong * 20 < dimmed
        case .smoke: dimmed == 0 && wrong == 0
        case .cord: wrong * 20 <= dimmed
        }
    #expect(isRight, "\(dimmed) \(wrong)")
}

/// A Larval Stalker takes something from the white only where the lamp still reaches it, and nothing once it is gone.
@Test(.needsDisc, .needsMetal, arguments: [(1, 0), (1, 0.8), (3, 0), (12, 0), (1, 1)] as [(Float, Float)])
@MainActor func lampOcclusionByTranslucentBody(distance: Float, fade: Float) async throws {
    let picture = try WhitePicture()
    let renderer = try #require(picture.output.runtime.renderer as? MetalRenderer)
    try NightStreet.register(on: renderer)
    var rules = CombatRules(opponents: .larvalStalkers)
    rules.time = .night
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: try TestDisc.combatAssets())
    world.reset(combatRules: rules)
    for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    let figure = try #require(world.combat?.figures.compactMap { $0 }.first)
    let model = figure.model, atlas = model.atlas
    #expect(model.translucent)

    // Enemies have their joints in the street's space.
    let root = try #require(figure.pose.joints.first).columns.3, yaw: Float = 0.7
    let turned = simd_quatf(angle: -yaw, axis: [0, 1, 0]).act([root.x, root.y, root.z])
    let place = picture.view.forward * 1.6, position = place - turned
    // Behind the body, and a little aside so that some of its faces look at it.
    let lamp = NightStreet.Lamp(
        position: place + SIMD3(0.6, 0.2, -0.8) * distance, direction: simd_normalize([-0.4, -0.2, 0.9]))
    let mesh = CharacterMesh(parent: picture.output.scene.root)
    let material = NightStreet.body(
        image: TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.unpacked()),
        as: .translucentBody, opacityThreshold: 0.4)
    NightStreet.light(material, .on, lamp: lamp)
    TranslucentBody.setFade(fade, on: material)
    mesh.install(model.skin, material: material, jointOrigins: true)
    mesh.pose(figure.pose.joints, variants: figure.pose.variants)
    mesh.place(at: position, yaw: yaw)

    let body = LampOcclusion.Body(
        skin: model.skin, atlas: atlas, pose: figure.pose, position: position, yaw: yaw, fade: fade)
    let view = picture.view
    // Half of the dither and a step of five bits: from here on the packet takes something away.
    let (dimmed, wrong) = try await picture.compare(darkest: 251, step: 3) { ray in
        let layers = body.layers(on: ray) { bone in
            NightBodyLight(.on, lamp: lamp, origin: bone, depth: simd_dot(bone - view.eye, view.forward))
        }
        return !WhitePixel.staysWhite(under: layers)
    }
    let isGone = fade == 1 || distance == 12
    #expect(isGone ? dimmed == 0 && wrong == 0 : dimmed > 60 && wrong * 12 < dimmed, "\(dimmed) \(wrong)")
}

/// In the game an enemy between the camera and Harry puts the flare out, and a step aside brings it back.
@Test(.needsDisc, .needsMetal)
@MainActor func enemyCoversTheLampOnTheStreet() throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }
    stage.install(world)
    var rules = CombatRules(opponents: .nurses)
    rules.time = .night
    world.reset(combatRules: rules)
    for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    let player = try #require(world.visiblePlayer), pose = try #require(resources.hero.pose(sample: player.sample))
    let lamp = NightStreet.Lamp(
        pose: pose, at: player.position + [0, resources.hero.rootHeight, 0], yaw: player.yaw)

    var time = 0.0
    func hasFlare(from eye: SIMD3<Float>) throws -> Bool {
        let way = simd_normalize(lamp.position - eye)
        let camera = CameraPose(position: eye, yaw: atan2(way.x, -way.z), pitch: -asin(way.y))
        // The first frame after a cut never shows the flare.
        for _ in 0..<12 {
            time += 0.04
            stage.render(
                camera: camera, fov: world.defaultFOV, player: player, hero: resources.hero, sceneTime: time,
                combat: world.combat)
        }
        return try #require(stage.lensFlare).flare.strength > 0.05
    }

    let figure = try #require(world.combat?.figures.compactMap { $0 }.first)
    let points = figure.model.skin.parts.flatMap(\.corners).map { corner -> SIMD3<Float> in
        let point = figure.pose.joints[corner.joint] * SIMD4(corner.point, 1)
        return [point.x, point.y, point.z]
    }
    let turn = simd_quatf(angle: -figure.yaw, axis: [0, 1, 0])
    let middle =
        figure.position + [0, figure.height, 0]
        + turn.act(points.reduce(.zero, +) / Float(points.count))
    let behind = lamp.position + (middle - lamp.position) * 1.3
    let aside = simd_normalize(simd_cross(middle - lamp.position, [0, 1, 0])) * 1.5
    #expect(try !hasFlare(from: behind))
    #expect(try hasFlare(from: behind + aside))
}

/// Blood puts the flare out, and a flake in front of its faint edge brings it back.
@Test(.needsDisc)
@MainActor func lampOcclusionCountsEffects() throws {
    let resources = try TestDisc.combatAssets(), root = Node(name: "Root")
    // High above the street, where nothing else stands.
    let occlusion = LampOcclusion(street: try TestDisc.map(.opening, loadStory: false), origin: [0, 500, 0])
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0), view = CameraView(camera)
    let particles = CombatParticles(parent: root, atlas: resources.effects, programmable: true)
    let center = view.forward * 1.5, bare = BloodSurface(height: 0, material: 0)
    var effects = CombatEffects(), random = CombatRandom()
    effects.hit(
        at: center, size: 3, owner: 0, anchor: center, camera: camera, surface: { _ in bare }, random: &random)
    effects.advance(
        CombatStep(vCount: 625), camera: camera, surface: { _ in bare }, random: &random, center: { _ in center })
    particles.update(effects, view: view, origin: .zero, fog: false)

    let points = (0..<4900).map { index -> SIMD3<Float> in
        view.forward * 4 + view.right * (Float(index % 70) - 35) * 0.03 + view.up * (Float(index / 70) - 35) * 0.03
    }
    let lamp = try #require(
        points.first { point in
            guard let ray = LampOcclusion.Ray(to: point, view: view) else { return false }

            let layers = particles.layers(on: ray)
            guard layers.count == 1, case .subtracts(let shade) = layers[0].paint else { return false }

            return shade.max() > 0 && shade.max() < 8
        })
    let snow = Snowfall(parent: root, programmable: true)
    snow.update(
        [SnowFlake(point: lamp * 0.27 - view.up * 0.009, brightness: 1)], view: view, origin: .zero, fov: 56,
        color: [48, 48, 48], isRound: false)

    func hides(_ effects: LampOcclusion.Effects) -> Bool {
        occlusion.hides(
            .init(position: lamp, direction: -view.forward), light: .on, view: view, bodies: [], effects: effects)
    }
    let nothing = hides(.init()), blood = hides(.init(particles: particles))
    let snowy = hides(.init(particles: particles, snow: snow))
    #expect(!nothing && blood && !snowy)

    // A cord in the dark, half a picture line above the ray.
    let beams = BeamMesh(parent: root, atlas: resources.beamAtlas, programmable: true)
    beams.isDark = true
    let middle = lamp * 0.4 + view.up * 0.004
    beams.update(
        nil, cord: StarterCord(right: middle + view.right * 0.4, left: middle - view.right * 0.4, player: middle),
        view: view, origin: .zero, fov: 56)
    let cord = hides(.init(beams: beams))
    #expect(cord)
}

/// Particle_BeamDraw at ae9ba34, particle.c 4297–4329: the cord is 255 in the light and 48 in the dark of a dark map.
@Test(.needsDisc)
@MainActor func cordDimsInTheDark() throws {
    let atlas = try TestDisc.combatAssets().beamAtlas
    let beams = BeamMesh(parent: Node(name: "Root"), atlas: atlas, programmable: true)
    let view = CameraView(CameraPose(position: .zero, yaw: 0, pitch: 0)), center = view.forward * 1.5
    let cord = StarterCord(right: center + view.right * 0.4, left: center - view.right * 0.4, player: center)
    // Half a picture line into the strip, whichever way it leans.
    let ray = try #require(LampOcclusion.Ray(to: (center - view.up * 0.004) * 2, view: view))
    func color() throws -> SIMD3<Int> {
        beams.update(nil, cord: cord, view: view, origin: .zero, fov: 56)
        guard case .replaces(let color) = try #require(beams.layers(on: ray).first).paint else { return .zero }

        return color
    }
    let bright = try color()
    beams.isDark = true
    let dark = try color()
    #expect(bright.min() > 0 && dark.min() > 0 && dark.max() < 13 && bright.min() > 3 * dark.max(), "\(bright) \(dark)")
}

/// A flake adds to the white, and only brings it back from in front of the blood.
@Test @MainActor func snowBringsTheWhiteBack() throws {
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0), view = CameraView(camera)
    let snow = Snowfall(parent: Node(name: "Root"), programmable: false),
        ray = try #require(LampOcclusion.Ray(to: view.forward * 4, view: view))
    func layers(at distance: Float) -> [WhitePixel.Layer] {
        // It stands on its point, so its middle is half of its 3 or 2 pixels higher.
        let height = distance * tan(28 * .pi / 180) / 255 * (distance < 2 ? 3 : 2)
        let flake = SnowFlake(point: view.forward * distance - view.up * height, brightness: 1)
        snow.update([flake], view: view, origin: .zero, fov: 56, color: [48, 48, 48], isRound: false)
        return snow.layers(on: ray, view: view)
    }
    let faint = WhitePixel.Layer(depth: 2, paint: .subtracts([1, 1, 0]))
    #expect(!WhitePixel.staysWhite(under: [faint]))
    #expect(layers(at: 1.5).count == 1 && layers(at: 3).count == 1 && layers(at: 5).isEmpty)
    #expect(WhitePixel.staysWhite(under: [faint] + layers(at: 1.5)))
    #expect(!WhitePixel.staysWhite(under: [faint] + layers(at: 3)))

    // White covers white, and any other color does not.
    #expect(WhitePixel.staysWhite(under: [.init(depth: 1, paint: .replaces([31, 31, 31]))]))
    #expect(!WhitePixel.staysWhite(under: [.init(depth: 1, paint: .replaces([31, 31, 30]))]))
}

private enum Effect: CaseIterable {
    case blood, smoke, cord
}

/// The original looks whether a white pixel is still white. This does it with every pixel of a white picture.
@MainActor private struct WhitePicture {
    static let fov: Float = 50

    private static let side = 200

    let output: RenderStage
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)

    var view: CameraView { CameraView(camera) }

    init() throws {
        output = try RenderStage { _ in }
        output.scene.environment.background = .color(Vector3(1, 1, 1))
    }

    /// - Parameters:
    ///   - darkest: The darkest channel that still counts as white.
    ///   - step: Looks at every so many pixels in both directions.
    /// - Returns: How many pixels are not white, and for how many `dims` says something else.
    func compare(
        darkest: UInt8, step: Int = 1, dims: (LampOcclusion.Ray) -> Bool
    ) async throws -> (dimmed: Int, wrong: Int) {
        output.present(camera: camera, origin: .zero, fov: Self.fov)
        let size = CGSize(width: Self.side, height: Self.side)
        let picture = try #require(await output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
        let reach = tan(Self.fov * .pi / 360)
        var dimmed = 0, wrong = 0
        for y in stride(from: 0, to: Self.side, by: step) {
            for x in stride(from: 0, to: Self.side, by: step) {
                let right = ((Float(x) + 0.5) / Float(Self.side) * 2 - 1) * reach
                let up = (1 - (Float(y) + 0.5) / Float(Self.side) * 2) * reach
                let end = (view.forward + view.right * right + view.up * up) * 4
                let ray = try #require(LampOcclusion.Ray(to: end, view: view))
                let start = (y * Self.side + x) * 4
                let isWhite = picture[start..<(start + 3)].allSatisfy { $0 >= darkest }
                dimmed += isWhite ? 0 : 1
                wrong += dims(ray) == isWhite ? 1 : 0
            }
        }
        return (dimmed, wrong)
    }
}

private func looking(at point: SIMD3<Float>, from eye: SIMD3<Float>) -> CameraView {
    let way = simd_normalize(point - eye)
    return CameraView(CameraPose(position: eye, yaw: atan2(way.x, -way.z), pitch: -asin(way.y)))
}
